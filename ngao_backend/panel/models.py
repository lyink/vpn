from django.conf import settings
from django.db import models
from django.utils import timezone


class SiteSettings(models.Model):
    free_daily_mb = models.PositiveIntegerField('Free data per day, in MB', default=500, help_text='0 means no limit.')
    free_devices = models.PositiveSmallIntegerField('Devices on the free plan', default=1)
    premium_devices = models.PositiveSmallIntegerField('Devices on Premium', default=5)
    support_email = models.EmailField('Support email', blank=True)
    support_phone = models.CharField('Support phone or WhatsApp', max_length=20, blank=True)

    @classmethod
    def load(cls):
        return cls.objects.get_or_create(pk=1)[0]


class Page(models.Model):
    """Text people can read in the app and on the web."""
    slug = models.SlugField(unique=True)
    title_en = models.CharField('Title in English', max_length=80)
    title_sw = models.CharField('Title in Kiswahili', max_length=80)
    body_en = models.TextField('Text in English', blank=True, help_text='Leave an empty line between paragraphs. Start a line with # for a heading.')
    body_sw = models.TextField('Text in Kiswahili', blank=True)
    published = models.BooleanField('Show it to everyone', default=False)
    updated = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['pk']

    def __str__(self):
        return self.title_en


class Activity(models.Model):
    """Who changed what in the panel."""
    staff = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True, related_name='+')
    staff_name = models.CharField(max_length=80)
    text = models.CharField(max_length=250)
    created = models.DateTimeField(default=timezone.now, db_index=True)

    class Meta:
        ordering = ['-created', '-pk']


def note(request, text):
    Activity.objects.create(staff=request.user, staff_name=request.user.label[:80], text=text[:250])
