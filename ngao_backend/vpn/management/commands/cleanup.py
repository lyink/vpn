from datetime import timedelta

from django.core.management.base import BaseCommand
from django.db.models import Q
from django.utils import timezone

from accounts.models import AppToken, LoginCode, User
from vpn.models import DailyUsage, Peer
from vpn.services import IDLE, UNUSED


class Command(BaseCommand):
    help = 'Deletes what is no longer needed. Run it once a day.'

    def handle(self, **options):
        now, today = timezone.now(), timezone.localdate()
        old = {
            'sign-in codes': LoginCode.objects.filter(created__lt=now - timedelta(days=2)),
            'unused server places': Peer.objects.filter(requested__lt=now - UNUSED).filter(
                Q(last_handshake=None) | Q(last_handshake__lt=now - IDLE)),
            'usage days': DailyUsage.objects.filter(day__lt=today - timedelta(days=90)),
            'old sign-ins': AppToken.objects.filter(last_used__lt=today - timedelta(days=180)),
            'guests gone 90 days': User.objects.filter(is_guest=True, role='', joined__lt=now - timedelta(days=90)).filter(
                Q(last_seen=None) | Q(last_seen__lt=today - timedelta(days=90))).exclude(premium_until__gt=now),
        }
        for name, rows in old.items():
            count = rows.count()
            rows.delete()
            self.stdout.write(f'{name}: {count}')
