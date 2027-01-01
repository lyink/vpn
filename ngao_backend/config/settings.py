import os
import sys
from pathlib import Path
from urllib.parse import urlsplit

import dj_database_url
from django.core.exceptions import ImproperlyConfigured

BASE_DIR = Path(__file__).resolve().parent.parent


def _load_env(path):
    """Read KEY=value lines. Real environment variables win."""
    if not path.exists():
        return
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith('#') or '=' not in line:
            continue
        key, value = line.split('=', 1)
        os.environ.setdefault(key.strip(), value.split(' #')[0].strip().strip('"\''))


_load_env(BASE_DIR / '.env')
env = os.environ.get

# Off unless asked for, so a forgotten setting can't expose a live site.
DEBUG = env('DEBUG', '0') == '1'
TESTING = 'test' in sys.argv
SECRET_KEY = env('SECRET_KEY') or ('development-only-key' if DEBUG or TESTING else '')
if not SECRET_KEY:
    raise ImproperlyConfigured('Set SECRET_KEY, or DEBUG=1 on your own computer. See .env.example.')

PUBLIC_URL = env('PUBLIC_URL', 'http://localhost:8000').rstrip('/')
ALLOWED_HOSTS = [h.strip() for h in env('ALLOWED_HOSTS', urlsplit(PUBLIC_URL).hostname).split(',') if h.strip()]
if DEBUG:
    ALLOWED_HOSTS = ['*']
CSRF_TRUSTED_ORIGINS = [PUBLIC_URL]

INSTALLED_APPS = [
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.humanize',
    'django.contrib.messages',
    'django.contrib.sessions',
    'django.contrib.staticfiles',
    'rest_framework',
    'accounts',
    'vpn',
    'billing',
    'panel',
]
MIDDLEWARE = [
    'django.middleware.security.SecurityMiddleware',
    'whitenoise.middleware.WhiteNoiseMiddleware',
    'django.contrib.sessions.middleware.SessionMiddleware',
    'django.middleware.common.CommonMiddleware',
    'django.middleware.csrf.CsrfViewMiddleware',
    'django.contrib.auth.middleware.AuthenticationMiddleware',
    'django.contrib.messages.middleware.MessageMiddleware',
    'django.middleware.clickjacking.XFrameOptionsMiddleware',
    'panel.middleware.ContentSecurityPolicy',
]
ROOT_URLCONF = 'config.urls'
WSGI_APPLICATION = 'config.wsgi.application'
TEMPLATES = [{
    'BACKEND': 'django.template.backends.django.DjangoTemplates',
    'APP_DIRS': True,
    'OPTIONS': {'context_processors': [
        'django.template.context_processors.request',
        'django.contrib.auth.context_processors.auth',
        'django.contrib.messages.context_processors.messages',
    ]},
}]

DATABASES = {'default': dj_database_url.parse(
    env('DATABASE_URL') or f'sqlite:///{BASE_DIR / "db.sqlite3"}', conn_max_age=60)}
# Shared by every worker process, so that limits count once. Made by
# "manage.py createcachetable".
CACHES = {'default': (
    {'BACKEND': 'django.core.cache.backends.locmem.LocMemCache'} if DEBUG or TESTING
    else {'BACKEND': 'django.core.cache.backends.db.DatabaseCache', 'LOCATION': 'cache'})}

AUTH_USER_MODEL = 'accounts.User'
AUTH_PASSWORD_VALIDATORS = [
    {'NAME': 'django.contrib.auth.password_validation.MinimumLengthValidator', 'OPTIONS': {'min_length': 10}},
    {'NAME': 'django.contrib.auth.password_validation.CommonPasswordValidator'},
    {'NAME': 'django.contrib.auth.password_validation.NumericPasswordValidator'},
]
LOGIN_URL = 'panel:login'
LOGIN_REDIRECT_URL = 'panel:overview'
PASSWORD_RESET_TIMEOUT = 60 * 60 * 3

LANGUAGE_CODE = 'en-gb'
TIME_ZONE = 'Africa/Dar_es_Salaam'
USE_I18N = True
USE_TZ = True
DEFAULT_AUTO_FIELD = 'django.db.models.BigAutoField'

STATIC_URL = 'static/'
STATIC_ROOT = BASE_DIR / 'staticfiles'
if not (DEBUG or TESTING):
    STORAGES = {
        'default': {'BACKEND': 'django.core.files.storage.FileSystemStorage'},
        'staticfiles': {'BACKEND': 'whitenoise.storage.CompressedManifestStaticFilesStorage'},
    }

PROXY_COUNT = int(env('PROXY_COUNT', '0'))
REST_FRAMEWORK = {
    'DEFAULT_AUTHENTICATION_CLASSES': ['accounts.auth.AppTokenAuthentication'],
    'DEFAULT_PERMISSION_CLASSES': ['rest_framework.permissions.IsAuthenticated'],
    'DEFAULT_RENDERER_CLASSES': ['rest_framework.renderers.JSONRenderer'],
    'DEFAULT_PARSER_CLASSES': ['rest_framework.parsers.JSONParser'],
    'EXCEPTION_HANDLER': 'config.errors.exception_handler',
    'NUM_PROXIES': PROXY_COUNT,
    # Per address. Generous, because a mobile network puts many people behind one.
    'DEFAULT_THROTTLE_RATES': {'code': '60/hour', 'verify': '120/hour', 'login': '60/hour', 'reset': '30/hour',
                               'guest': '40/hour', 'google': '60/hour', 'config': '60/min'},
}

# Google sign-in: the OAuth web client ID(s) the app signs in with, comma-separated. Empty turns it off.
GOOGLE_CLIENT_IDS = [c.strip() for c in env('GOOGLE_CLIENT_IDS', '').split(',') if c.strip()]

# Push notifications: path to the Firebase service account JSON. Empty sends nothing.
FIREBASE_CREDENTIALS = env('FIREBASE_CREDENTIALS', '')

SMS_BACKEND = env('SMS_BACKEND', 'console')
BEEM_API_KEY, BEEM_SECRET_KEY, BEEM_SENDER = env('BEEM_API_KEY', ''), env('BEEM_SECRET_KEY', ''), env('BEEM_SENDER', '')
SMS_DAILY_LIMIT = int(env('SMS_DAILY_LIMIT', '2000'))

EMAIL_HOST = env('EMAIL_HOST', '')
# Without EMAIL_HOST a live site sends no email at all: the console backend
# would write password reset links, which work like passwords, to the log.
EMAIL_BACKEND = 'django.core.mail.backends.' + (
    'smtp' if EMAIL_HOST else 'console' if DEBUG or TESTING else 'dummy') + '.EmailBackend'
EMAIL_PORT = int(env('EMAIL_PORT', '587'))
EMAIL_HOST_USER, EMAIL_HOST_PASSWORD = env('EMAIL_HOST_USER', ''), env('EMAIL_HOST_PASSWORD', '')
EMAIL_USE_TLS = EMAIL_PORT == 587
EMAIL_USE_SSL = EMAIL_PORT == 465
EMAIL_TIMEOUT = 15
DEFAULT_FROM_EMAIL = env('DEFAULT_FROM_EMAIL', 'NgaoVPN <no-reply@localhost>')

SESSION_COOKIE_AGE = 60 * 60 * 12
if not (DEBUG or TESTING):
    SESSION_COOKIE_SECURE = CSRF_COOKIE_SECURE = True
    SECURE_SSL_REDIRECT = True
    SECURE_HSTS_SECONDS = 60 * 60 * 24 * 30
    if PROXY_COUNT:
        # Your proxy must set this header itself and drop any it receives.
        SECURE_PROXY_SSL_HEADER = ('HTTP_X_FORWARDED_PROTO', 'https')

LOGGING = {
    'version': 1, 'disable_existing_loggers': False,
    'handlers': {'console': {'class': 'logging.StreamHandler'}},
    'root': {'handlers': ['console'], 'level': 'WARNING'},
    'loggers': {'ngao': {'level': 'INFO'}},
}
