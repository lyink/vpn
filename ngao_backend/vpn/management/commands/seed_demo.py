import base64
import random
from datetime import timedelta

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone

from accounts.models import User
from billing.models import Payment, Plan
from vpn.models import DailyUsage, Device, Peer, Server

SERVERS = [
    ('ke-1', 'KE', 'Kenya', 'Kenya', 'Nairobi', -1.3, 36.8, 0, 1, 90), ('tz-1', 'TZ', 'Tanzania', 'Tanzania', 'Dar es Salaam', -6.8, 39.3, 0, 1, 50),
    ('za-1', 'ZA', 'South Africa', 'Afrika Kusini', 'Johannesburg', -26.2, 28, 0, 1, 70), ('de-1', 'DE', 'Germany', 'Ujerumani', 'Frankfurt', 50.1, 8.7, 1, 0, 60),
    ('nl-1', 'NL', 'Netherlands', 'Uholanzi', 'Amsterdam', 52.4, 4.9, 0, 0, 80), ('gb-1', 'GB', 'United Kingdom', 'Uingereza', 'London', 51.5, -.1, 1, 0, 40),
    ('sg-1', 'SG', 'Singapore', 'Singapoo', 'Singapore', 1.35, 103.8, 1, 0, 60), ('us-1', 'US', 'United States', 'Marekani', 'New York', 40.7, -74, 1, 0, 30)]
FIRST = 'Asha Juma Neema Baraka Zawadi Hamisi Rehema Daudi Mwanaidi Elia Salma Joseph Halima Emmanuel Subira Rashid'.split()
LAST = 'Mushi Kimaro Mrema Said Mwakyusa Ngowi Lyimo Hassan Massawe Komba Shayo Temba'.split()


class Command(BaseCommand):
    help = 'Fills an empty development database with made-up servers, people and payments.'

    @transaction.atomic
    def handle(self, **options):
        if not settings.DEBUG:
            raise CommandError('Only for development: set DEBUG=1.')
        if Server.objects.exists():
            raise CommandError('There are servers already. Use an empty database.')
        rng, now, today = random.Random(7), timezone.now(), timezone.localdate()

        def key():
            return base64.b64encode(rng.randbytes(32)).decode()
        servers = [Server.objects.create(code=c, country_code=cc, country_en=en, country_sw=sw, city=city, latitude=lat, longitude=lon,
                                         premium=bool(pro), recommended=bool(rec), capacity=cap, host=f'{c}.example.com', simulated=True,
                                         public_key=key(), cpu=rng.randint(8, 45), last_seen=now)
                   for c, cc, en, sw, city, lat, lon, pro, rec, cap in SERVERS]
        Server.objects.filter(code='us-1').update(simulated=False, last_seen=now - timedelta(hours=5))
        plans, slots = list(Plan.objects.all()), {s.pk: 1 for s in servers}
        for n in range(220):
            guest = n % 6 == 5
            name = '' if guest else f'{rng.choice(FIRST)} {rng.choice(LAST)}'
            user = User.objects.create(name=name, is_guest=guest, phone=None if guest else f'+255{rng.choice("67")}{n:03d}{rng.randint(0, 99999):05d}',
                                       email=f'{name.split()[0].lower()}{n}@example.com' if n % 3 == 0 and not guest else None, password='!',
                                       joined=now - timedelta(days=rng.expovariate(1 / 40)), last_seen=today - timedelta(days=int(rng.expovariate(1 / 3))))
            if not guest and rng.random() < .3:
                plan = rng.choices(plans, [3, 4, 6, 1])[0]
                paid = now - timedelta(days=rng.uniform(0, 28))
                Payment.objects.create(user=user, plan=plan, amount=plan.price, days=plan.days, method=rng.choice(['mobile', 'mobile', 'mobile', 'google', 'bank']),
                                       reference=f'DEMO{n:05d}', created=paid, status='refunded' if n % 29 == 0 else 'paid')
                if n % 29:
                    user.premium_until = paid + timedelta(days=plan.days)
                    user.save()
            DailyUsage.objects.bulk_create(DailyUsage(user=user, day=today - timedelta(days=d), bytes=int(rng.expovariate(1 / (9e8 if user.is_premium else 1.8e8))))
                                           for d in range(14) if rng.random() < .62)
            device = Device.objects.create(user=user, public_key=key(), last_used=now - timedelta(hours=rng.expovariate(1 / 20)))
            server = rng.choices(servers[:7], [30, 24, 14, 10, 12, 6, 4])[0]
            if server.premium and not user.is_premium:
                server = servers[0]
            slots[server.pk] += 1
            Peer.objects.create(server=server, device=device, slot=slots[server.pk], preshared_key=key(), requested=device.last_used,
                                last_handshake=now + timedelta(hours=6) if rng.random() < .45 else device.last_used)
        self.stdout.write('Made 8 servers and 220 people. None of them are real.')
