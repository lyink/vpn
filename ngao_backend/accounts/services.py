import logging
import re
import secrets
from datetime import timedelta

from django.conf import settings
from django.contrib.auth.tokens import default_token_generator
from django.core.mail import send_mail
from django.db import IntegrityError, transaction
from django.db.models import F
from django.utils import timezone
from django.utils.crypto import constant_time_compare, salted_hmac
from django.utils.encoding import force_bytes
from django.utils.http import urlsafe_base64_encode
from rest_framework.exceptions import APIException, ValidationError

from . import sms
from .models import LoginCode, User

log = logging.getLogger('ngao')
CODE_LIFE = timedelta(minutes=5)
RESEND_AFTER = timedelta(seconds=40)
PER_HOUR, ATTEMPTS = 5, 5
WRONG = 'That code isn’t right, or it has expired.'


class Unavailable(APIException):
    status_code = 503
    default_detail = 'We couldn’t send the code. Please try again in a few minutes.'


class TooSoon(APIException):
    status_code = 429
    default_detail = 'Please wait a little before asking for another code.'


def clean_phone(text):
    phone = re.sub(r'[\s-]', '', str(text or ''))
    if not re.fullmatch(r'\+255[67]\d{8}', phone):
        raise ValidationError('Enter a Tanzanian mobile number.')
    return phone


def _hash(phone, code):
    return salted_hmac('login-code', f'{phone}:{code}', algorithm='sha256').hexdigest()


def send_code(phone, name='', email=''):
    now = timezone.now()
    recent = LoginCode.objects.filter(phone=phone, created__gt=now - timedelta(hours=1))
    if recent.filter(created__gt=now - RESEND_AFTER).exists() or recent.count() >= PER_HOUR:
        raise TooSoon()
    if LoginCode.objects.filter(created__gt=now - timedelta(days=1)).count() >= settings.SMS_DAILY_LIMIT:
        log.error('SMS_DAILY_LIMIT reached: no more sign-in codes today')
        raise Unavailable()
    known = User.objects.filter(phone=phone).exists()
    if email and not known and User.objects.filter(email=email).exists():
        raise ValidationError('That email already has an account. Sign in instead.')
    code = f'{secrets.randbelow(10 ** 6):06d}'
    row = LoginCode.objects.create(phone=phone, code_hash=_hash(phone, code),
                                   name='' if known else name, email='' if known else email)
    try:
        sms.send(phone, f'{code} ni namba yako ya NgaoVPN / is your NgaoVPN code. Usimpe mtu / Do not share it.')
    except sms.SmsError as e:
        log.error('SMS failed: %s', e)
        row.delete()
        raise Unavailable() from e


def verify_code(phone, code):
    """Returns the signed-in user, making the account the first time."""
    row = LoginCode.objects.filter(phone=phone, used=False, created__gt=timezone.now() - CODE_LIFE).order_by('-created').first()
    # Count the try before checking it, so parallel guesses can't share one.
    if row is None or not LoginCode.objects.filter(pk=row.pk, used=False, attempts__lt=ATTEMPTS).update(attempts=F('attempts') + 1):
        raise ValidationError(WRONG)
    if not constant_time_compare(row.code_hash, _hash(phone, code)):
        raise ValidationError(WRONG)
    if not LoginCode.objects.filter(pk=row.pk, used=False).update(used=True):
        raise ValidationError(WRONG)
    user = User.objects.filter(phone=phone).first()
    if user is None:
        email = row.email if row.email and not User.objects.filter(email=row.email).exists() else None
        try:
            with transaction.atomic():
                user = User.objects.create_user(phone=phone, email=email, name=row.name)
        except IntegrityError:
            user = User.objects.get(phone=phone)
    if not user.is_active:
        raise ValidationError('This account is suspended. Contact support.')
    return user


def send_reset(email):
    """Sends a link when the account exists. The caller answers the same either way."""
    user = User.objects.filter(email=email.strip().lower(), is_active=True).first()
    if user is None:
        return
    if not settings.EMAIL_HOST and not (settings.DEBUG or settings.TESTING):
        log.error('Password reset asked for, but EMAIL_HOST is not set, so no email was sent')
        return
    link = f'{settings.PUBLIC_URL}/reset/{urlsafe_base64_encode(force_bytes(user.pk))}/{default_token_generator.make_token(user)}/'
    try:
        send_mail('Reset your NgaoVPN password', (
            f'Open this link to choose a new password. It works for 3 hours.\n{link}\n\n'
            f'Fungua kiungo hiki kuchagua nenosiri jipya. Kinafanya kazi kwa saa 3.\n\n'
            'If you didn’t ask for this, ignore this email. / Kama hukuomba, puuza barua pepe hii.\n'), None, [user.email])
    except OSError as e:
        log.error('Reset email failed: %s', e)
