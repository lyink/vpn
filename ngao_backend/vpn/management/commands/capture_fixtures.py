"""Saves the running backend's answers as test files for the app.

    python manage.py runserver            # in one terminal
    python manage.py capture_fixtures ../ngao_vpn/test/fixtures

Development only. It makes three people (phones +255700000001 to 3), and a
real-looking server that it removes again. Tokens and keys are replaced with
REDACTED before anything is written.
"""
import base64
import json
import secrets
import urllib.error
import urllib.request
from datetime import timedelta
from pathlib import Path

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.utils import timezone

from accounts.models import AppToken, User
from billing.models import Payment, Plan
from panel.models import Page
from vpn.models import DailyUsage, Device, Server


def key():
    return base64.b64encode(secrets.token_bytes(32)).decode()


class Command(BaseCommand):
    help = 'Development only: saves API answers from the running server as app test fixtures.'

    def add_arguments(self, parser):
        parser.add_argument('folder', help='Such as ../ngao_vpn/test/fixtures')
        parser.add_argument('--url', default='http://127.0.0.1:8000/v1', help='Where runserver answers')

    def handle(self, folder, url, **options):
        if not settings.DEBUG:
            raise CommandError('Only for development: set DEBUG=1.')
        self.out, self.url = Path(folder), url.rstrip('/')
        self.out.mkdir(parents=True, exist_ok=True)
        free, premium, over = self.people()
        Server.objects.filter(code='fx-1').delete()
        real = Server.objects.create(code='fx-1', country_code='TZ', country_en='Tanzania', country_sw='Tanzania',
                                     city='Dodoma', latitude=-6.2, longitude=35.7, host='fx1.example.com',
                                     public_key=key(), last_seen=timezone.now(), recommended=True)
        premium_server = Server.objects.filter(premium=True, active=True).first()
        busy = Server.objects.filter(simulated=True, premium=False, active=True).first()
        page = Page.objects.get(slug='privacy')
        was_published = page.published
        try:
            self.save('guest', 'POST', '/auth/guest/', body={}, scrub=['token'])
            self.save('me_free', 'GET', '/me/', free)
            self.save('me_premium', 'GET', '/me/', premium)
            self.save('servers', 'GET', '/servers/', free)
            self.save('plans', 'GET', '/plans/')
            self.save('usage_free', 'GET', '/usage/', free)
            self.save('usage_premium', 'GET', '/usage/', premium)
            self.save('usage_over', 'GET', '/usage/', over)
            devices = self.save('devices', 'GET', '/devices/', free)
            self.save('payments', 'GET', '/payments/', free)
            self.save('payments_empty', 'GET', '/payments/', over)
            Page.objects.filter(pk=page.pk).update(published=False)
            self.save('page_unpublished', 'GET', '/pages/privacy/')
            Page.objects.filter(pk=page.pk).update(published=True)
            self.save('page', 'GET', '/pages/privacy/')
            self.save('config_ok', 'POST', '/servers/fx-1/config/', premium, {'public_key': key()},
                      scrub=['preshared_key', 'server_public_key'])
            if premium_server:
                self.save('config_premium', 'POST', f'/servers/{premium_server.code}/config/', free, {'public_key': key()})
            self.save('config_limit', 'POST', '/servers/fx-1/config/', over, {'public_key': key()})
            if busy:
                self.save('config_busy', 'POST', f'/servers/{busy.code}/config/', free, {'public_key': key()})
            self.save('config_gone', 'POST', '/servers/nowhere/config/', free, {'public_key': key()})
            self.save('config_bad_key', 'POST', '/servers/fx-1/config/', free, {'public_key': 'nope'})
            self.save('unauthorized', 'GET', '/me/', 'not-a-real-token')
            other = next(d for d in devices if not d['this_phone'])
            self.save('device_delete', 'DELETE', f"/devices/{other['id']}/", free)
            self.save('device_missing', 'DELETE', '/devices/999999/', free)
        finally:
            real.delete()
            Page.objects.filter(pk=page.pk).update(published=was_published)
        self.stdout.write(self.style.SUCCESS(f'Saved to {self.out}'))

    def people(self):
        tokens = []
        month, week = Plan.objects.get(code='month'), Plan.objects.get(code='week')
        for phone, name, premium, used in (('+255700000001', 'Fixture Free', False, 123456789),
                                           ('+255700000002', 'Fixture Premium', True, 123456789),
                                           ('+255700000003', 'Fixture Over', False, 600 * 10 ** 6)):
            User.objects.filter(phone=phone).delete()
            user = User.objects.create_user(phone=phone, name=name,
                                            premium_until=timezone.now() + timedelta(days=30) if premium else None)
            raw = AppToken.issue(user)
            DailyUsage.objects.create(user=user, day=timezone.localdate(), bytes=used)
            if name != 'Fixture Over':
                mine = Device.objects.create(user=user, public_key=key())
                Device.objects.create(user=user, public_key=key())
                AppToken.objects.filter(user=user).update(device=mine)
                Payment.objects.create(user=user, plan=month, amount=month.price, days=month.days, method='mobile',
                                       reference=secrets.token_hex(6))
                Payment.objects.create(user=user, plan=week, amount=week.price, days=week.days, method='mobile',
                                       reference=secrets.token_hex(6), status=Payment.REFUNDED)
            tokens.append(raw)
        return tokens

    def save(self, name, method, path, token=None, body=None, scrub=()):
        data = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(self.url + path, data=data, method=method)
        request.add_header('Accept', 'application/json')
        if data is not None:
            request.add_header('Content-Type', 'application/json')
        if token:
            request.add_header('Authorization', 'Token ' + token)
        try:
            with urllib.request.urlopen(request) as response:
                status, raw = response.status, response.read()
        except urllib.error.HTTPError as e:
            status, raw = e.code, e.read()
        except urllib.error.URLError as e:
            raise CommandError(f'Nothing answered at {self.url}. Start runserver first. ({e.reason})')
        answer = json.loads(raw) if raw else None
        for field in scrub:
            if isinstance(answer, dict) and field in answer:
                answer[field] = 'REDACTED'
        with open(self.out / f'{name}.json', 'w', encoding='utf-8') as f:
            json.dump({'status': status, 'body': answer}, f, ensure_ascii=False, indent=1)
        self.stdout.write(f'{name}: {status}')
        return answer
