from django.core.cache import cache
from django.utils import timezone
from rest_framework.authentication import BaseAuthentication
from rest_framework.exceptions import AuthenticationFailed

from .models import AppToken, hash_token


class AppTokenAuthentication(BaseAuthentication):
    """Reads "Authorization: Token <token>"."""

    def authenticate(self, request):
        kind, _, raw = request.headers.get('Authorization', '').partition(' ')
        if kind.lower() != 'token' or not raw:
            return None
        token = AppToken.objects.select_related('user').filter(key_hash=hash_token(raw.strip())).first()
        if token is None or not token.user.is_active:
            raise AuthenticationFailed('Please sign in again.')
        today = timezone.localdate()
        if token.last_used != today:
            AppToken.objects.filter(pk=token.pk).update(last_used=today)
        if token.user.last_seen != today:
            type(token.user).objects.filter(pk=token.user.pk).update(last_seen=today)
        return token.user, token

    def authenticate_header(self, request):
        return 'Token'


# Counts wrong passwords per account, wherever they come from.
FAILS, WINDOW = 10, 15 * 60


def _key(email):
    return 'fails:' + hash_token(email.strip().lower())


def locked(email):
    return cache.get(_key(email), 0) >= FAILS


def count_failure(email):
    key = _key(email)
    if not cache.add(key, 1, WINDOW):
        try:
            cache.incr(key)
        except ValueError:
            cache.set(key, 1, WINDOW)


def clear_failures(email):
    cache.delete(_key(email))
