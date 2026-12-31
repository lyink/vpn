from datetime import timedelta

from django.db import transaction
from django.utils import timezone

from accounts.models import User

from .models import Payment


@transaction.atomic
def add_days(user, days):
    """Adds Premium after any time already paid for."""
    row = User.objects.select_for_update().get(pk=user.pk)
    now = timezone.now()
    row.premium_until = max(row.premium_until or now, now) + timedelta(days=days)
    row.save(update_fields=['premium_until'])
    user.premium_until = row.premium_until


@transaction.atomic
def take_days(user, days):
    row = User.objects.select_for_update().get(pk=user.pk)
    if row.premium_until:
        row.premium_until -= timedelta(days=days)
        row.save(update_fields=['premium_until'])
        user.premium_until = row.premium_until


@transaction.atomic
def record_payment(payment):
    """Saves a new payment and turns on the Premium it bought."""
    payment.days = payment.plan.days
    payment.save()
    add_days(payment.user, payment.days)


@transaction.atomic
def refund(payment):
    """Marks it refunded and takes back its days. False if it already was."""
    if not Payment.objects.filter(pk=payment.pk, status=Payment.PAID).update(status=Payment.REFUNDED):
        return False
    if payment.user:
        take_days(payment.user, payment.days)
    return True
