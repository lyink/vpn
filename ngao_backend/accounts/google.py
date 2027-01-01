"""Google sign-in: checks the ID token the app got from Google.

GOOGLE_CLIENT_IDS in .env lists the OAuth web client ID(s) the app asks Google
for. A token is accepted only when Google signed it, it is for one of those
IDs, it hasn't expired, and the email is verified. Tokens are never logged.
"""
from django.conf import settings

ISSUERS = {'accounts.google.com', 'https://accounts.google.com'}


class GoogleError(Exception):
    pass


def is_ready():
    return bool(settings.GOOGLE_CLIENT_IDS)


def verify(id_token):
    """Returns (sub, email, name). Raises GoogleError when the token can't be trusted."""
    from google.auth.transport.requests import Request
    from google.oauth2 import id_token as google_id_token
    try:
        info = google_id_token.verify_oauth2_token(id_token, Request(), audience=settings.GOOGLE_CLIENT_IDS)
    except ValueError as e:
        raise GoogleError('invalid') from e
    if info.get('iss') not in ISSUERS:
        raise GoogleError('issuer')
    if not info.get('email') or not info.get('email_verified'):
        raise GoogleError('email')
    return info['sub'], info['email'].strip().lower(), (info.get('name') or '')[:80]
