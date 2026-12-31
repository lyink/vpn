import base64
import io
import re
import secrets
import time
from datetime import timedelta
from unittest.mock import patch

from django.core import mail
from django.core.cache import cache
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from accounts.models import AppToken, LoginCode, User
from billing.models import Payment, Plan
from panel.models import Activity, Page, SiteSettings
from vpn.models import DailyUsage, Peer, Server

PHONE = '+255712345678'


def key():
    return base64.b64encode(secrets.token_bytes(32)).decode()


class Base(TestCase):
    def setUp(self):
        cache.clear()
        self.api = APIClient()

    def server(self, code='ke-1', **more):
        s = Server.objects.create(**{**dict(code=code, country_code='KE', country_en='Kenya', country_sw='Kenya', city='Nairobi', latitude=-1.3,
                                            longitude=36.8, host='ke1.example.com', public_key=key(), last_seen=timezone.now()), **more})
        s.raw = s.new_token()
        return s

    def client_for(self, user):
        c = APIClient()
        c.credentials(HTTP_AUTHORIZATION='Token ' + AppToken.issue(user))
        return c

    def person(self, premium=False, **more):
        return User.objects.create_user(premium_until=timezone.now() + timedelta(days=5) if premium else None, **more)

    def sync(self, server, peers=None, digest=''):
        body = {'public_key': server.public_key, 'cpu': 10, 'digest': digest}
        if peers is not None:
            body['peers'] = peers
        return APIClient().post('/agent/sync/', body, format='json', HTTP_AUTHORIZATION='Bearer ' + server.raw)

    def report(self, public_key, rx=0, tx=0, ago=5):
        return {'public_key': public_key, 'rx': rx, 'tx': tx, 'handshake': int(time.time()) - ago}


class SignIn(Base):
    def ask(self, **more):
        with patch('accounts.sms.send') as send:
            r = self.api.post('/v1/auth/otp/', {'phone': PHONE, **more}, format='json')
        return r, (re.search(r'\d{6}', send.call_args[0][1]).group() if send.called else None)

    def verify(self, code):
        return self.api.post('/v1/auth/otp/verify/', {'phone': PHONE, 'code': code}, format='json')

    def test_new_account_then_me_then_logout(self):
        r, code = self.ask(name='Asha Mushi', email='Asha@Example.com')
        self.assertEqual(r.status_code, 204)
        data = self.verify(code).json()
        self.assertEqual(data['account'], {'name': 'Asha Mushi', 'email': 'asha@example.com', 'phone': PHONE, 'premium': False, 'premium_expires': None})
        c = APIClient()
        c.credentials(HTTP_AUTHORIZATION='Token ' + data['token'])
        self.assertEqual(c.get('/v1/me/').json(), data['account'])
        self.assertEqual(c.post('/v1/auth/logout/', {}, format='json').status_code, 204)
        self.assertEqual(c.get('/v1/me/').status_code, 401)

    def test_code_works_once(self):
        _, code = self.ask()
        self.assertEqual(self.verify(code).status_code, 200)
        self.assertEqual(self.verify(code).status_code, 400)

    def test_five_wrong_guesses_end_the_code(self):
        _, code = self.ask()
        wrong = '000000' if code != '000000' else '111111'
        for _ in range(5):
            self.assertEqual(self.verify(wrong).status_code, 400)
        self.assertEqual(self.verify(code).status_code, 400)

    def test_code_expires(self):
        _, code = self.ask()
        LoginCode.objects.update(created=timezone.now() - timedelta(minutes=6))
        self.assertEqual(self.verify(code).status_code, 400)

    def test_codes_are_limited(self):
        self.ask()
        self.assertEqual(self.ask()[0].status_code, 429)
        for n in range(4):
            LoginCode.objects.update(created=timezone.now() - timedelta(minutes=2))
            self.assertEqual(self.ask()[0].status_code, 204)
        LoginCode.objects.update(created=timezone.now() - timedelta(minutes=2))
        self.assertEqual(self.ask()[0].status_code, 429)

    def test_errors_are_one_line(self):
        for body in ({}, {'phone': '+254712345678'}, {'phone': PHONE, 'email': 'x'}):
            r = self.api.post('/v1/auth/otp/', body, format='json')
            self.assertEqual(r.status_code, 400)
            self.assertIsInstance(r.json()['detail'], str)

    def test_reset_password_then_email_login(self):
        user = self.person(phone=PHONE, email='asha@example.com')
        old = self.client_for(user)
        self.assertEqual(self.api.post('/v1/auth/password-reset/', {'email': 'ASHA@example.com'}, format='json').status_code, 204)
        self.assertEqual(self.api.post('/v1/auth/password-reset/', {'email': 'no@example.com'}, format='json').status_code, 204)
        self.assertEqual(len(mail.outbox), 1)
        page = self.client.get(re.search(r'/reset/\S+', mail.outbox[0].body).group(), follow=True)
        self.client.post(page.redirect_chain[-1][0], {'new_password1': 'ngao-kali-99', 'new_password2': 'ngao-kali-99'})
        self.assertEqual(old.get('/v1/me/').status_code, 401)
        login = lambda p: self.api.post('/v1/auth/login/', {'email': 'asha@example.com', 'password': p}, format='json').status_code
        self.assertEqual(login('ngao-kali-99'), 200)
        for _ in range(10):
            login('wrong')
        self.assertEqual(login('ngao-kali-99'), 400)

    def test_a_live_site_without_email_sends_and_logs_no_reset_link(self):
        self.person(phone=PHONE, email='asha@example.com')
        with self.settings(DEBUG=False, TESTING=False, EMAIL_HOST=''), self.assertLogs('ngao', 'ERROR') as logs:
            r = self.api.post('/v1/auth/password-reset/', {'email': 'asha@example.com'}, format='json')
        self.assertEqual(r.status_code, 204, 'The answer is the same, so it reveals nothing')
        self.assertEqual(len(mail.outbox), 0)
        self.assertNotIn('/reset/', ' '.join(logs.output))

    def test_guest_and_delete(self):
        data = self.api.post('/v1/auth/guest/', {}, format='json').json()
        self.assertEqual((data['account']['name'], data['account']['email']), ('', None))
        c = APIClient()
        c.credentials(HTTP_AUTHORIZATION='Token ' + data['token'])
        self.assertEqual(c.delete('/v1/me/').status_code, 204)
        self.assertFalse(User.objects.exists())


class Connecting(Base):
    def config(self, client, server, k):
        return client.post(f'/v1/servers/{server.code}/config/', {'public_key': k}, format='json')

    def test_server_list_and_config(self):
        s = self.server(network6='fd42:8::/64')
        self.server('off', active=False), self.server('gone', last_seen=timezone.now() - timedelta(minutes=5)), self.server('new', public_key='')
        c = self.client_for(self.person())
        listed = c.get('/v1/servers/').json()
        self.assertEqual([x['id'] for x in listed], ['ke-1'])
        self.assertEqual(set(listed[0]), {'id', 'country_en', 'country_sw', 'country_code', 'city', 'longitude', 'latitude', 'load', 'premium', 'recommended', 'probe_host', 'probe_port'})
        k = key()
        r = self.config(c, s, k).json()
        self.assertEqual(r['addresses'], ['10.8.0.2/32', 'fd42:8::2/128'])
        self.assertEqual((r['server_public_key'], r['endpoint'], r['dns']), (s.public_key, 'ke1.example.com:51820', ['1.1.1.1', '9.9.9.9']))
        self.assertEqual(self.config(c, s, k).json(), r)  # The same place next time
        peers = self.sync(s).json()['peers']
        self.assertEqual(peers, [{'public_key': k, 'preshared_key': r['preshared_key'], 'allowed_ips': r['addresses']}])

    def test_premium_server_needs_premium(self):
        s = self.server(premium=True)
        self.assertEqual(self.config(self.client_for(self.person()), s, key()).status_code, 403)
        rich = self.person(premium=True)
        self.assertEqual(self.config(self.client_for(rich), s, key()).status_code, 200)
        self.assertEqual(len(self.sync(s).json()['peers']), 1)
        User.objects.filter(pk=rich.pk).update(premium_until=timezone.now())
        self.assertEqual(self.sync(s).json()['peers'], [])

    def test_free_allowance_and_counting(self):
        s, user, k = self.server(), self.person(), key()
        c = self.client_for(user)
        self.config(c, s, k)
        used = lambda: DailyUsage.objects.get(user=user).bytes
        self.sync(s, [self.report(k, 100, 200)])
        self.sync(s, [self.report(k, 150, 200)])
        self.assertEqual(used(), 350)
        self.sync(s, [self.report(k, 10, 0)])  # The server restarted
        self.assertEqual(used(), 360)
        r = self.sync(s, [self.report(k, 10, 500_000_000)])
        self.assertEqual(r.json()['peers'], [])
        self.assertEqual(self.config(c, s, k).status_code, 403)
        User.objects.filter(pk=user.pk).update(premium_until=timezone.now() + timedelta(days=1))
        self.assertEqual(self.config(c, s, k).status_code, 200)

    def test_new_phone_replaces_the_idle_one_but_not_a_connected_one(self):
        s, user, a, b = self.server(), self.person(), key(), key()
        c = self.client_for(user)
        self.config(c, s, a)
        self.assertEqual(self.config(c, s, b).status_code, 200)
        self.assertEqual([d.public_key for d in user.devices.all()], [b])
        self.sync(s, [self.report(b, 1, 1)])
        self.assertEqual(self.config(c, s, a).status_code, 403)

    def test_addresses_are_reused_and_run_out_cleanly(self):
        s = self.server(network='10.9.0.0/28')
        got = [self.config(self.client_for(self.person()), s, key()) for _ in range(14)]
        self.assertEqual([r.status_code for r in got], [200] * 13 + [503])
        self.assertEqual(got[12].json()['addresses'], ['10.9.0.14/32'])
        Peer.objects.filter(slot=5).delete()
        self.assertEqual(self.config(self.client_for(self.person()), s, key()).json()['addresses'], ['10.9.0.5/32'])

    def test_logout_and_suspension_cut_access(self):
        s, user = self.server(), self.person()
        c = self.client_for(user)
        self.config(c, s, key())
        User.objects.filter(pk=user.pk).update(is_active=False)
        self.assertEqual(self.sync(s).json()['peers'], [])
        self.assertEqual(c.get('/v1/servers/').status_code, 401)
        User.objects.filter(pk=user.pk).update(is_active=True)
        c.post('/v1/auth/logout/', {}, format='json')
        self.assertFalse(Peer.objects.exists())

    def test_agent_needs_its_own_token_and_gets_changes_only(self):
        s = self.server()
        self.assertEqual(APIClient().post('/agent/sync/', {}, format='json', HTTP_AUTHORIZATION='Bearer nope').status_code, 401)
        self.assertEqual(self.client_for(self.person()).post('/agent/sync/', {}, format='json').status_code, 401)
        self.assertEqual(APIClient().post('/v1/servers/ke-1/config/', {}, format='json', HTTP_AUTHORIZATION='Token ' + s.raw).status_code, 401)
        self.assertIsNone(self.sync(s, digest=self.sync(s).json()['digest']).json()['peers'])

    def test_bad_keys(self):
        s, c = self.server(), self.client_for(self.person())
        for bad in ('', 'x', None, 5, key() + '\nAllowedIPs = 0.0.0.0/0'):
            self.assertEqual(self.config(c, s, bad).status_code, 400)

    def test_cleanup(self):
        from django.core.management import call_command
        s = self.server()
        self.config(self.client_for(self.person()), s, key())
        Peer.objects.update(requested=timezone.now() - timedelta(hours=1))
        call_command('cleanup', stdout=io.StringIO())
        self.assertFalse(Peer.objects.exists())


class Panel(Base):
    def setUp(self):
        super().setUp()
        self.staff = {r: User.objects.create_user(f'{r}@example.com', 'ngao-kali-99', name=r.title(), role=r) for r in ('support', 'manager', 'owner')}
        self.who = self.person(name='Asha <b>', phone=PHONE)
        self.s = self.server()

    def test_who_can_open_what(self):
        w, s, plan, page = self.who.pk, self.s.pk, Plan.objects.first().pk, Page.objects.first().pk
        pages = {'support': ['', 'people/', f'people/{w}/', 'servers/', f'servers/{s}/', 'plans/', 'payments/'],
                 'manager': [f'people/{w}/payment/', 'servers/add/', f'servers/{s}/edit/', f'plans/{plan}/', 'plans/add/', 'pages/', f'pages/{page}/', 'activity/', 'payments/download/'],
                 'owner': ['settings/', 'staff/']}
        order = list(pages)
        for role in order:
            self.client.force_login(self.staff[role])
            for need in order:
                for url in pages[need]:
                    want = 200 if order.index(role) >= order.index(need) else 403
                    self.assertEqual(self.client.get('/panel/' + url).status_code, want, (role, url))
        for user in (None, self.who):
            self.client.logout()
            if user:
                self.client.force_login(user)
            for url in sum(pages.values(), []):
                self.assertIn(self.client.get('/panel/' + url).status_code, (302, 403), url)

    def test_support_cannot_give_premium_or_touch_staff(self):
        self.client.force_login(self.staff['support'])
        self.assertEqual(self.client.post(f'/panel/people/{self.who.pk}/grant/', {'days': 9, 'reason': 'x'}).status_code, 403)
        self.assertEqual(self.client.post(f'/panel/people/{self.staff["owner"].pk}/suspend/').status_code, 403)
        self.assertEqual(self.client.post(f'/panel/people/{self.who.pk}/suspend/').status_code, 302)
        self.assertTrue(Activity.objects.filter(staff_name='Support').exists())

    def test_payment_and_refund(self):
        self.client.force_login(self.staff['manager'])
        month = Plan.objects.get(code='month')
        post = lambda ref: self.client.post(f'/panel/people/{self.who.pk}/payment/', {'plan': month.pk, 'amount': '', 'method': 'mobile', 'reference': ref})
        post('A1'), post('A2')
        self.assertContains(post('A2'), 'already recorded')
        self.who.refresh_from_db()
        self.assertAlmostEqual((self.who.premium_until - timezone.now()).days, 59, delta=1)
        p = Payment.objects.get(reference='A2')
        self.assertEqual(p.amount, 8000)
        for _ in range(2):  # The second does nothing
            self.client.post(f'/panel/payments/{p.pk}/refund/')
        self.who.refresh_from_db()
        self.assertAlmostEqual((self.who.premium_until - timezone.now()).days, 29, delta=1)
        self.client.post(f'/panel/people/{self.who.pk}/delete/')
        self.assertEqual(Payment.objects.filter(user=None).count(), 2)

    def test_csv_has_no_formulas(self):
        self.who.name = '=1+1'
        self.who.save()
        Payment.objects.create(user=self.who, plan=Plan.objects.first(), amount=1, days=1, method='cash', reference='@x')
        self.client.force_login(self.staff['manager'])
        text = b''.join(self.client.get('/panel/payments/download/').streaming_content).decode()
        self.assertIn("'=1+1", text)
        self.assertIn("'@x", text)

    def test_add_server_shows_token_once(self):
        self.client.force_login(self.staff['manager'])
        r = self.client.post('/panel/servers/add/', dict(city='Dodoma', country_en='Tanzania', country_sw='Tanzania', country_code='tz', latitude='-6.2', longitude='35.7', code='tz-9',
                                                         host='tz9.example.com', port=51820, probe_port=8443, network='10.8.0.0/20', network6='', dns='1.1.1.1', capacity=100, active='on'), follow=True)
        self.assertContains(r, 'NGAO_TOKEN=')
        self.assertNotContains(self.client.get(r.redirect_chain[-1][0]), 'NGAO_TOKEN=')
        bad = self.client.post('/panel/servers/add/', dict(code='x', network='8.8.8.0/24', dns='dns.google', host='a b'))
        for text in ('private network', 'Enter IP addresses', 'host name'):
            self.assertContains(bad, text)

    def test_names_are_escaped_and_search_works(self):
        self.client.force_login(self.staff['support'])
        self.assertContains(self.client.get('/panel/people/?q=0712 345'), 'Asha &lt;b&gt;')
        self.assertContains(self.client.get('/panel/people/?q=zzz'), 'No one matches')

    def test_sign_in(self):
        go = lambda e, p, n='': self.client.post('/panel/login/' + n, {'email': e, 'password': p})
        self.who.email = 'asha@example.com'
        self.who.set_password('ngao-kali-99')
        self.who.save()
        self.assertContains(go('asha@example.com', 'ngao-kali-99'), 'match a staff account')
        self.assertEqual(go('owner@example.com', 'ngao-kali-99', '?next=https://evil.example/').url, '/panel/')

    def test_staff_changes(self):
        self.client.force_login(self.staff['owner'])
        self.client.post('/panel/staff/', {'name': 'New', 'email': 'new@example.com', 'role': 'support'})
        self.assertEqual(User.objects.get(email='new@example.com').role, 'support')
        self.assertEqual(len(mail.outbox), 1)
        self.client.post(f'/panel/staff/{self.staff["owner"].pk}/', {'role': ''})
        self.staff['owner'].refresh_from_db()
        self.assertEqual(self.staff['owner'].role, 'owner')

    def test_public_pages(self):
        self.assertEqual(self.client.get('/privacy/').status_code, 404)
        Page.objects.filter(slug='privacy').update(published=True, body_en='# Hi\n<script>x</script>')
        self.assertContains(self.client.get('/privacy/'), '&lt;script&gt;')
        self.assertEqual(self.client.get('/v1/pages/privacy/').status_code, 200)
        self.assertEqual(self.client.get('/v1/pages/terms/').json()['detail'].count('\n'), 0)
        self.assertEqual(len(self.client.get('/v1/plans/').json()), 4)
        self.assertEqual(self.client.get('/health/').json(), {'ok': True})
        SiteSettings.load()
