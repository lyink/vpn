import base64
import json
import logging
import urllib.error
import urllib.request

from django.conf import settings

log = logging.getLogger('ngao')


class SmsError(Exception):
    pass


def is_ready():
    return settings.SMS_BACKEND == 'beem' and all([settings.BEEM_API_KEY, settings.BEEM_SECRET_KEY, settings.BEEM_SENDER])


def send(phone, text):
    if settings.SMS_BACKEND == 'beem':
        return _beem(phone, text)
    if not (settings.DEBUG or settings.TESTING):
        # Never write live sign-in codes to a log.
        raise SmsError('SMS_BACKEND is not set up')
    log.info('SMS to %s: %s', phone, text)


def _beem(phone, text):
    auth = base64.b64encode(f'{settings.BEEM_API_KEY}:{settings.BEEM_SECRET_KEY}'.encode()).decode()
    body = {'source_addr': settings.BEEM_SENDER, 'schedule_time': '', 'encoding': 0, 'message': text,
            'recipients': [{'recipient_id': 1, 'dest_addr': phone.lstrip('+')}]}
    request = urllib.request.Request(
        'https://apisms.beem.africa/v1/send', data=json.dumps(body).encode(),
        headers={'Content-Type': 'application/json', 'Authorization': f'Basic {auth}'})
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            answer = json.load(response)
    except urllib.error.HTTPError as e:
        raise SmsError(f'Beem answered {e.code}: {e.read(300)!r}') from e
    except (OSError, ValueError) as e:
        raise SmsError(f'Could not reach Beem: {e}') from e
    if not answer.get('successful'):
        raise SmsError(f'Beem refused the message: {answer}')
