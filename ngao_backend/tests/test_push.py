import io
import urllib.error
from datetime import timedelta
from unittest import mock

from django.core.management import call_command
from django.test import TestCase, override_settings
from django.utils import timezone
from rest_framework.test import APIClient

from accounts import push
from accounts.models import AppToken, PushToken, User


def signed_in(**fields):
    user = User.objects.create_user(**fields)
    raw = AppToken.issue(user)
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION='Token ' + raw)
    return user, client


class Registration(TestCase):
    def test_needs_a_session(self):
        self.assertEqual(APIClient().put('/v1/push/', {'token': 'x'}, format='json').status_code, 401)

    def test_one_token_per_session_updated_and_removed(self):
        user, c = signed_in(is_guest=True)
        self.assertEqual(c.put('/v1/push/', {'token': 'fcm-1', 'lang': 'sw'}, format='json').status_code, 204)
        self.assertEqual(c.put('/v1/push/', {'token': 'fcm-2', 'lang': 'sw'}, format='json').status_code, 204)
        row = PushToken.objects.get()
        self.assertEqual((row.token, row.lang, row.session.user_id), ('fcm-2', 'sw', user.pk))
        self.assertEqual(c.delete('/v1/push/').status_code, 204)
        self.assertFalse(PushToken.objects.exists())

    def test_bad_language_is_refused(self):
        _, c = signed_in(is_guest=True)
        self.assertEqual(c.put('/v1/push/', {'token': 'x', 'lang': 'fr'}, format='json').status_code, 400)

    def test_signing_out_removes_the_token(self):
        _, c = signed_in(is_guest=True)
        c.put('/v1/push/', {'token': 'fcm-1'}, format='json')
        self.assertEqual(c.post('/v1/auth/logout/', {}, format='json').status_code, 204)
        self.assertFalse(PushToken.objects.exists())


class Sending(TestCase):
    def setUp(self):
        self.user, c = signed_in(is_guest=True)
        c.put('/v1/push/', {'token': 'fcm-sw', 'lang': 'sw'}, format='json')
        texts = {'en': ('Hello', 'English'), 'sw': ('Habari', 'Kiswahili')}
        self.texts = texts

    def test_nothing_is_sent_without_credentials(self):
        with mock.patch.object(push, '_post') as post:
            self.assertEqual(push.send(self.user, self.texts), 0)
            post.assert_not_called()

    @override_settings(FIREBASE_CREDENTIALS='/dev/null')
    def test_sent_in_the_phones_language(self):
        with mock.patch.object(push, '_access_token', return_value=('access', 'proj')), \
                mock.patch.object(push, '_post', return_value=200) as post:
            self.assertEqual(push.send(self.user, self.texts), 1)
        project, access, message = post.call_args.args
        self.assertEqual((project, access), ('proj', 'access'))
        self.assertEqual(message['token'], 'fcm-sw')
        self.assertEqual(message['notification'], {'title': 'Habari', 'body': 'Kiswahili'})

    @override_settings(FIREBASE_CREDENTIALS='/dev/null')
    def test_a_token_firebase_no_longer_knows_is_forgotten(self):
        gone = urllib.error.HTTPError('u', 404, 'Not Found', {}, io.BytesIO(b''))
        with mock.patch.object(push, '_access_token', return_value=('access', 'proj')), \
                mock.patch.object(push, '_post', side_effect=gone):
            self.assertEqual(push.send(self.user, self.texts), 0)
        self.assertFalse(PushToken.objects.exists())

    @override_settings(FIREBASE_CREDENTIALS='/dev/null')
    def test_a_broken_key_file_doesnt_break_the_caller(self):
        with mock.patch.object(push, '_access_token', side_effect=ValueError('bad key')), \
                self.assertLogs('ngao', 'ERROR') as logs:
            self.assertEqual(push.send(self.user, self.texts), 0)
        self.assertNotIn('bad key', ' '.join(logs.output), 'Only the error type is logged')


class Reminders(TestCase):
    def run_command(self):
        out = io.StringIO()
        call_command('send_reminders', stdout=out)
        return out.getvalue()

    def test_premium_ending_within_a_day_is_reminded_once_per_renewal(self):
        now = timezone.now()
        soon = User.objects.create_user(is_guest=True, premium_until=now + timedelta(hours=20))
        later = User.objects.create_user(is_guest=True, premium_until=now + timedelta(days=3))
        ended = User.objects.create_user(is_guest=True, premium_until=now - timedelta(hours=1))
        with mock.patch.object(push, 'send', return_value=1) as send:
            self.assertIn('1 people', self.run_command())
            self.assertEqual([c.args[0].pk for c in send.call_args_list], [soon.pk])
            self.assertIn('0 people', self.run_command(), 'Not twice')
            soon.premium_until = now + timedelta(hours=23)  # Renewed, and again near its end
            soon.save()
            self.assertIn('1 people', self.run_command())
        for u in (later, ended):
            u.refresh_from_db()
            self.assertIsNone(u.premium_reminded)
