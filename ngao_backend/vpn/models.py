import base64
import binascii
import ipaddress
import secrets
from datetime import timedelta

from django.conf import settings
from django.core.exceptions import ValidationError
from django.core.validators import MaxValueValidator, MinValueValidator, RegexValidator
from django.db import models
from django.utils import timezone

from accounts.models import hash_token

ONLINE_FOR = timedelta(seconds=60)
# WireGuard shakes hands every two minutes while in use.
CONNECTED_FOR = timedelta(minutes=3)


def check_key(value):
    try:
        ok = len(base64.b64decode(value, validate=True)) == 32
    except (binascii.Error, ValueError):
        ok = False
    if not ok:
        raise ValidationError('This isn’t a WireGuard key.')


def check_network(value):
    try:
        net = ipaddress.IPv4Network(value)
    except ValueError:
        raise ValidationError('Enter a network such as 10.8.0.0/20.')
    if not net.is_private or not 16 <= net.prefixlen <= 28:
        raise ValidationError('Use a private network between /16 and /28.')


def check_network6(value):
    try:
        net = ipaddress.IPv6Network(value)
    except ValueError:
        raise ValidationError('Enter a network such as fd42:8::/64.')
    if net.prefixlen > 64:
        raise ValidationError('Use /64 or larger.')


def check_dns(value):
    try:
        found = [ipaddress.ip_address(p.strip()) for p in value.split(',')]
    except ValueError:
        raise ValidationError('Enter IP addresses separated by commas.')
    if len(found) > 3:
        raise ValidationError('Use at most three.')


host_validator = RegexValidator(r'^(?=.{1,253}$)[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$', 'Enter a host name or IPv4 address.')


class ServerQuerySet(models.QuerySet):
    def online(self):
        ready = models.Q(last_seen__gt=timezone.now() - ONLINE_FOR)
        if settings.DEBUG or settings.TESTING:
            ready |= models.Q(simulated=True)
        return self.filter(ready).exclude(public_key='')


class Server(models.Model):
    code = models.SlugField('Short code', max_length=20, unique=True, help_text='Such as ke-1. The app uses it, so it can’t change later.')
    country_code = models.CharField('Country code', max_length=2, validators=[RegexValidator(r'^[A-Za-z]{2}$', 'Use two letters, such as KE.')])
    country_en = models.CharField('Country in English', max_length=60)
    country_sw = models.CharField('Country in Kiswahili', max_length=60)
    city = models.CharField(max_length=60)
    latitude = models.FloatField(validators=[MinValueValidator(-90), MaxValueValidator(90)])
    longitude = models.FloatField(validators=[MinValueValidator(-180), MaxValueValidator(180)])

    host = models.CharField('Address', max_length=253, validators=[host_validator], help_text='The host name or IP that phones connect to.')
    port = models.PositiveIntegerField('WireGuard port (UDP)', default=51820, validators=[MinValueValidator(1), MaxValueValidator(65535)])
    probe_port = models.PositiveIntegerField('Speed check port (TCP)', default=8443, validators=[MinValueValidator(1), MaxValueValidator(65535)],
                                             help_text='The app times a connection here to show the response time.')
    network = models.CharField('Private network', max_length=18, default='10.8.0.0/20', validators=[check_network])
    network6 = models.CharField('Private IPv6 network', max_length=43, blank=True, validators=[check_network6],
                                help_text='Leave empty if the machine has no IPv6. IPv6 traffic is then blocked, so it can’t leak.')
    dns = models.CharField('DNS', max_length=130, default='1.1.1.1, 9.9.9.9', validators=[check_dns])
    capacity = models.PositiveIntegerField('Most people at once', default=250, validators=[MinValueValidator(1)])

    premium = models.BooleanField('Premium only', default=False)
    recommended = models.BooleanField(default=False)
    active = models.BooleanField('Offer it in the app', default=True)
    simulated = models.BooleanField(default=False, editable=False)

    # Filled in by the agent.
    token_hash = models.CharField(max_length=64, blank=True, editable=False, db_index=True)
    public_key = models.CharField(max_length=44, blank=True, editable=False)
    cpu = models.PositiveSmallIntegerField(default=0, editable=False)
    last_seen = models.DateTimeField(null=True, editable=False)

    objects = ServerQuerySet.as_manager()

    class Meta:
        ordering = ['country_en', 'city', 'code']

    def __str__(self):
        return f'{self.city}, {self.country_en}'

    def new_token(self):
        raw = secrets.token_urlsafe(32)
        self.token_hash = hash_token(raw)
        self.save(update_fields=['token_hash'])
        return raw

    @property
    def flag(self):
        return self.country_code.lower()

    @property
    def is_online(self):
        if self.simulated:
            return settings.DEBUG or settings.TESTING
        return bool(self.public_key and self.last_seen and self.last_seen > timezone.now() - ONLINE_FOR)

    @property
    def status(self):
        if not self.active:
            return 'off'
        if self.is_online:
            return 'online'
        return 'offline' if self.last_seen else 'new'

    def load(self, connected):
        """How busy it looks to people, 0 to 100."""
        return min(100, max(self.cpu, round(connected * 100 / self.capacity)))

    def as_json(self, connected):
        return {'id': self.code, 'country_en': self.country_en, 'country_sw': self.country_sw,
                'country_code': self.country_code.upper(), 'city': self.city, 'longitude': self.longitude,
                'latitude': self.latitude, 'load': self.load(connected), 'premium': self.premium,
                'recommended': self.recommended, 'probe_host': None if self.simulated else self.host,
                'probe_port': self.probe_port}


class Device(models.Model):
    """One installed app, known by the public key it made."""
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='devices')
    public_key = models.CharField(max_length=44, unique=True)
    created = models.DateTimeField(auto_now_add=True)
    last_used = models.DateTimeField(default=timezone.now)

    class Meta:
        ordering = ['-last_used']


class Peer(models.Model):
    """A device's place on one server."""
    server = models.ForeignKey(Server, on_delete=models.CASCADE, related_name='peers')
    device = models.ForeignKey(Device, on_delete=models.CASCADE, related_name='peers')
    slot = models.PositiveIntegerField()
    preshared_key = models.CharField(max_length=44)
    requested = models.DateTimeField(default=timezone.now)
    last_handshake = models.DateTimeField(null=True, db_index=True)
    # The server's running counters, kept only to work out what is new.
    received = models.BigIntegerField(default=0)
    sent = models.BigIntegerField(default=0)

    class Meta:
        constraints = [models.UniqueConstraint(fields=['server', 'slot'], name='one_peer_per_slot'),
                       models.UniqueConstraint(fields=['server', 'device'], name='one_peer_per_device')]

    def addresses(self, server=None):
        server = server or self.server
        out = [f'{ipaddress.IPv4Network(server.network)[self.slot]}/32']
        if server.network6:
            out.append(f'{ipaddress.IPv6Network(server.network6)[self.slot]}/128')
        return out


class DailyUsage(models.Model):
    """Bytes per person per day. No sites, no addresses and no times."""
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='usage')
    day = models.DateField(db_index=True)
    bytes = models.BigIntegerField(default=0)

    class Meta:
        constraints = [models.UniqueConstraint(fields=['user', 'day'], name='one_usage_per_day')]
