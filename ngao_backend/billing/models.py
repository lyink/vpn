from django.conf import settings
from django.db import models
from django.utils import timezone


class Plan(models.Model):
    code = models.SlugField(max_length=20, unique=True)
    name_en = models.CharField('Name in English', max_length=40)
    name_sw = models.CharField('Name in Kiswahili', max_length=40)
    price = models.PositiveIntegerField('Price in TZS')
    days = models.PositiveSmallIntegerField('Days of Premium')
    renews = models.BooleanField('Renews by itself', default=False)
    active = models.BooleanField('On sale', default=True)
    position = models.PositiveSmallIntegerField('Order', default=0)

    class Meta:
        ordering = ['position', 'price']

    def __str__(self):
        return self.name_en

    @property
    def per_month(self):
        return round(self.price / self.days * 30)

    def as_json(self):
        return {'code': self.code, 'name_en': self.name_en, 'name_sw': self.name_sw, 'price': self.price,
                'currency': 'TZS', 'days': self.days, 'renews': self.renews}


class Payment(models.Model):
    PAID, REFUNDED = 'paid', 'refunded'
    METHODS = [('mobile', 'Mobile money'), ('bank', 'Bank transfer'), ('cash', 'Cash'),
               ('google', 'Google Play'), ('apple', 'App Store')]

    # Kept for the accounts after a person deletes theirs, without their name.
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True, related_name='payments')
    plan = models.ForeignKey(Plan, on_delete=models.PROTECT, related_name='payments')
    amount = models.PositiveIntegerField('Amount in TZS')
    days = models.PositiveSmallIntegerField()
    method = models.CharField(max_length=10, choices=METHODS)
    reference = models.CharField(max_length=80)
    status = models.CharField(max_length=10, choices=[(PAID, 'Paid'), (REFUNDED, 'Refunded')], default=PAID)
    created = models.DateTimeField(default=timezone.now, db_index=True)
    recorded_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True, related_name='+')

    class Meta:
        ordering = ['-created', '-pk']
        constraints = [models.UniqueConstraint(fields=['method', 'reference'], name='payment_once',
                                               violation_error_message='A payment with this reference is already recorded.')]

    def as_json(self):
        return {'id': self.pk, 'plan_en': self.plan.name_en, 'plan_sw': self.plan.name_sw, 'amount': self.amount,
                'currency': 'TZS', 'status': self.status, 'created': self.created.isoformat()}
