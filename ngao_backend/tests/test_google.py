from unittest import mock

from django.core.cache import cache
from django.test import TestCase, override_settings
from rest_framework.test import APIClient

from accounts import google
from accounts.models import User

URL = '/v1/auth/google/'


@override_settings(GOOGLE_CLIENT_IDS=['web-client.apps.googleusercontent.com'])
class GoogleSignIn(TestCase):
    def setUp(self):
        cache.clear()  # Sign-in limits count per address

    def post(self, verified=('sub-1', 'asha@example.com', 'Asha Mushi')):
        with mock.patch.object(google, 'verify', return_value=verified) as v:
            r = APIClient().post(URL, {'id_token': 'a-google-id-token'}, format='json')
        return r, v

    def test_first_sign_in_makes_an_account(self):
        r, v = self.post()
        self.assertEqual(r.status_code, 200)
        v.assert_called_once_with('a-google-id-token')
        self.assertTrue(r.json()['token'])
        self.assertEqual(r.json()['account']['email'], 'asha@example.com')
        self.assertEqual(r.json()['account']['name'], 'Asha Mushi')
        u = User.objects.get()
        self.assertEqual((u.google_sub, u.is_guest), ('sub-1', False))
        self.assertFalse(u.has_usable_password())

    def test_the_same_google_account_signs_in_to_the_same_account(self):
        self.post()
        r, _ = self.post(('sub-1', 'new-address@example.com', 'Asha'))
        self.assertEqual(r.status_code, 200)
        self.assertEqual(User.objects.count(), 1)

    def test_an_existing_email_account_is_linked(self):
        existing = User.objects.create_user(email='asha@example.com', password='ngao-kali-99')
        r, _ = self.post()
        self.assertEqual(r.status_code, 200)
        existing.refresh_from_db()
        self.assertEqual(existing.google_sub, 'sub-1')
        self.assertTrue(existing.check_password('ngao-kali-99'), 'The password still works')

    def test_an_email_linked_to_another_google_account_is_refused(self):
        User.objects.create_user(email='asha@example.com', google_sub='sub-other')
        r, _ = self.post()
        self.assertEqual(r.status_code, 400)
        self.assertIn('different Google account', r.json()['detail'])

    def test_a_suspended_account_is_refused(self):
        User.objects.create_user(email='asha@example.com', google_sub='sub-1', is_active=False)
        r, _ = self.post()
        self.assertEqual(r.status_code, 403)

    def test_a_token_google_doesnt_accept_is_refused(self):
        with mock.patch.object(google, 'verify', side_effect=google.GoogleError('invalid')):
            r = APIClient().post(URL, {'id_token': 'forged'}, format='json')
        self.assertEqual(r.status_code, 400)
        self.assertFalse(User.objects.exists())

    @override_settings(GOOGLE_CLIENT_IDS=[])
    def test_off_until_a_client_id_is_set(self):
        r, v = self.post()
        self.assertEqual(r.status_code, 503)
        v.assert_not_called()


class Verify(TestCase):
    """The real check, with Google's library answering instead of the network."""

    @override_settings(GOOGLE_CLIENT_IDS=['web'])
    def test_unverified_email_and_wrong_issuer_are_refused(self):
        base = {'iss': 'https://accounts.google.com', 'sub': 's', 'email': 'a@b.co', 'email_verified': True}
        path = 'google.oauth2.id_token.verify_oauth2_token'
        with mock.patch(path, return_value=base):
            self.assertEqual(google.verify('t'), ('s', 'a@b.co', ''))
        with mock.patch(path, return_value={**base, 'email_verified': False}):
            with self.assertRaises(google.GoogleError):
                google.verify('t')
        with mock.patch(path, return_value={**base, 'iss': 'evil.example.com'}):
            with self.assertRaises(google.GoogleError):
                google.verify('t')
        with mock.patch(path, side_effect=ValueError('Token expired')):
            with self.assertRaises(google.GoogleError):
                google.verify('t')
