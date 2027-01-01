"""Push notifications through Firebase Cloud Messaging (HTTP v1).

FIREBASE_CREDENTIALS in .env is the path to the Firebase service account JSON
(readable only by the app's user). Without it nothing is sent, so development
and tests never reach Firebase. Tokens and keys are never logged.
"""
import json
import logging
import urllib.error
import urllib.request

from django.conf import settings

from .models import PushToken

log = logging.getLogger('ngao')
SCOPE = 'https://www.googleapis.com/auth/firebase.messaging'
_credentials = None


def is_ready():
    return bool(settings.FIREBASE_CREDENTIALS)


def _access_token():
    """A short-lived OAuth token for the service account, refreshed when needed."""
    global _credentials
    from google.auth.transport.requests import Request
    from google.oauth2 import service_account
    if _credentials is None:
        _credentials = service_account.Credentials.from_service_account_file(settings.FIREBASE_CREDENTIALS, scopes=[SCOPE])
    if not _credentials.valid:
        _credentials.refresh(Request())
    return _credentials.token, _credentials.project_id


def _post(project, access, message):
    request = urllib.request.Request(
        f'https://fcm.googleapis.com/v1/projects/{project}/messages:send',
        data=json.dumps({'message': message}).encode(),
        headers={'Authorization': f'Bearer {access}', 'Content-Type': 'application/json'})
    with urllib.request.urlopen(request, timeout=10) as response:
        return response.status


def send(user, texts):
    """texts is {'en': (title, body), 'sw': (title, body)}. Returns how many phones got it."""
    if not is_ready():
        return 0
    rows = list(PushToken.objects.filter(session__user=user))
    if not rows:
        return 0
    try:
        access, project = _access_token()
    except Exception as e:  # A broken or missing key file must not break the caller
        log.error('Push: cannot use FIREBASE_CREDENTIALS (%s)', type(e).__name__)
        return 0
    sent = 0
    for row in rows:
        title, body = texts.get(row.lang) or texts['en']
        message = {'token': row.token, 'notification': {'title': title, 'body': body},
                   'android': {'priority': 'normal'}}
        try:
            _post(project, access, message)
            sent += 1
        except urllib.error.HTTPError as e:
            if e.code in (400, 404):
                # UNREGISTERED or INVALID_ARGUMENT: the app was removed or the token is stale.
                row.delete()
            else:
                log.warning('Push: Firebase answered %s', e.code)
        except OSError as e:
            log.warning('Push: could not reach Firebase (%s)', type(e).__name__)
    return sent
