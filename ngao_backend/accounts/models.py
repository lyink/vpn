import hashlib
import secrets

from django.contrib.auth.models import AbstractBaseUser, BaseUserManager
from django.db import models

from django.utils import timezone


class UserManager(BaseUserManager):
    def create_user(self, email=None, password=None, **fields):
        user = self.model(email=email.strip().lower() if email else None, **fields)
        user.set_password(password)  # None leaves it unusable
        user.save()
        return user

    def create_superuser(self, email, password=None, **fields):
        fields.setdefault('role', User.OWNER)
        return self.create_user(email, password, **fields)

    def get_by_natural_key(self, email):
        return self.get(email=(email or '').strip().lower())

    def premium(self):
        return self.filter(premium_until__gt=timezone.now())


class User(AbstractBaseUser):
    """Someone who uses the app, or runs it when they have a role."""
    OWNER, MANAGER, SUPPORT = 'owner', 'manager', 'support'
    ROLES = [(OWNER, 'Owner'), (MANAGER, 'Manager'), (SUPPORT, 'Support')]

    name = models.CharField(max_length=80, blank=True)
    phone = models.CharField(max_length=13, unique=True, null=True, blank=True)
    email = models.EmailField(unique=True, null=True, blank=True)
    # Google's stable account id ("sub"), set on the first Google sign-in.
    google_sub = models.CharField(max_length=64, unique=True, null=True, blank=True)
    is_guest = models.BooleanField(default=False)
    is_active = models.BooleanField(default=True)
    role = models.CharField(max_length=10, choices=ROLES, blank=True, db_index=True)
    premium_until = models.DateTimeField(null=True, blank=True, db_index=True)
    # The premium_until value a "Premium ends tomorrow" push was sent for, so it goes once per renewal.
    premium_reminded = models.DateTimeField(null=True, blank=True)
    joined = models.DateTimeField(default=timezone.now, db_index=True)
    last_seen = models.DateField(null=True, blank=True)

    objects = UserManager()
    USERNAME_FIELD = 'email'

    class Meta:
        ordering = ['-joined', '-pk']

    def __str__(self):
        return self.label

    @property
    def label(self):
        return self.name or self.phone or self.email or f'Guest {self.pk}'

    @property
    def is_premium(self):
        return bool(self.premium_until and self.premium_until > timezone.now())

    @property
    def is_staff(self):
        return bool(self.role)

    def can(self, role):
        """True when this person's role is at least the one named."""
        order = ['', self.SUPPORT, self.MANAGER, self.OWNER]
        return self.is_active and order.index(self.role) >= order.index(role)

    def as_json(self):
        return {'name': self.name, 'email': self.email, 'phone': self.phone, 'premium': self.is_premium,
                'premium_expires': self.premium_until.isoformat() if self.is_premium else None}


def hash_token(raw):
    return hashlib.sha256(raw.encode()).hexdigest()


class AppToken(models.Model):
    """One signed-in phone. Only a hash is kept, so a leaked table can't sign in."""
    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name='tokens')
    key_hash = models.CharField(max_length=64, unique=True)
    device = models.ForeignKey('vpn.Device', on_delete=models.SET_NULL, null=True, related_name='tokens')
    created = models.DateTimeField(auto_now_add=True)
    last_used = models.DateField(default=timezone.localdate)

    @classmethod
    def issue(cls, user):
        raw = secrets.token_urlsafe(32)
        cls.objects.create(user=user, key_hash=hash_token(raw))
        return raw


class LoginCode(models.Model):
    """A sign-in code sent by SMS, with the details of a new account if there is one."""
    phone = models.CharField(max_length=13)
    code_hash = models.CharField(max_length=64)
    name = models.CharField(max_length=80, blank=True)
    email = models.EmailField(blank=True)
    created = models.DateTimeField(default=timezone.now, db_index=True)
    attempts = models.PositiveSmallIntegerField(default=0)
    used = models.BooleanField(default=False)

    class Meta:
        indexes = [models.Index(fields=['phone', '-created'])]



class PushToken(models.Model):
    """Where to send push notifications for one signed-in phone. It belongs to
    the session, so signing out, removing the device or ending the session
    deletes it too."""
    session = models.OneToOneField(AppToken, on_delete=models.CASCADE, related_name='push')
    token = models.CharField(max_length=4096)
    lang = models.CharField(max_length=2, default='en')
    updated = models.DateTimeField(auto_now=True)
