from datetime import timedelta

from django.core.management.base import BaseCommand
from django.db.models import F, Q
from django.utils import timezone

from accounts import push
from accounts.models import User

ENDS_TOMORROW = {
    'en': ('Premium ends tomorrow', 'Your NgaoVPN Premium ends in less than a day. Renew to keep unlimited data and every server.'),
    'sw': ('Premium inaisha kesho', 'Premium yako ya NgaoVPN inaisha ndani ya siku moja. Rudia ili uendelee na data bila kikomo na seva zote.'),
}


class Command(BaseCommand):
    help = 'Sends "Premium ends tomorrow" push notifications. Run it every hour or once a day.'

    def handle(self, **options):
        now = timezone.now()
        due = User.objects.filter(premium_until__gt=now, premium_until__lte=now + timedelta(days=1)).filter(
            Q(premium_reminded__isnull=True) | ~Q(premium_reminded=F('premium_until')))
        people = phones = 0
        for user in due:
            phones += push.send(user, ENDS_TOMORROW)
            # Once per renewal, whether or not a phone could be reached.
            User.objects.filter(pk=user.pk).update(premium_reminded=user.premium_until)
            people += 1
        self.stdout.write(f'Premium ends tomorrow: {people} people, {phones} phones')
