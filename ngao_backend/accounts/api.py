from django.contrib.auth import authenticate
from rest_framework import serializers
from rest_framework.exceptions import APIException, PermissionDenied, ValidationError
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from . import auth, google, services
from .models import AppToken, PushToken, User


def session(user):
    return Response({'token': AppToken.issue(user), 'account': user.as_json()})


def read(serializer, request):
    form = serializer(data=request.data)
    form.is_valid(raise_exception=True)
    return form.validated_data


class Open(APIView):
    """A call made before signing in."""
    authentication_classes = []
    permission_classes = [AllowAny]
    throttle_classes = [ScopedRateThrottle]


class CodeRequest(serializers.Serializer):
    phone = serializers.CharField(max_length=20)
    name = serializers.CharField(max_length=80, required=False, allow_blank=True)
    email = serializers.EmailField(required=False, allow_blank=True, error_messages={'invalid': 'Enter a full email address.'})


class SendCode(Open):
    throttle_scope = 'code'

    def post(self, request):
        data = read(CodeRequest, request)
        services.send_code(services.clean_phone(data['phone']), data.get('name', '').strip(), data.get('email', '').lower())
        return Response(status=204)


class CodeCheck(serializers.Serializer):
    phone = serializers.CharField(max_length=20)
    code = serializers.RegexField(r'^\d{6}$', error_messages={'invalid': 'Enter all 6 digits.'})


class VerifyCode(Open):
    throttle_scope = 'verify'

    def post(self, request):
        data = read(CodeCheck, request)
        return session(services.verify_code(services.clean_phone(data['phone']), data['code']))


class Credentials(serializers.Serializer):
    email = serializers.EmailField()
    password = serializers.CharField(max_length=200, trim_whitespace=False)


class Login(Open):
    throttle_scope = 'login'

    def post(self, request):
        data = read(Credentials, request)
        if auth.locked(data['email']):
            raise ValidationError('Too many tries. Wait 15 minutes, or reset your password.')
        user = authenticate(request, username=data['email'], password=data['password'])
        if user is None:
            auth.count_failure(data['email'])
            raise ValidationError('That email and password don’t match.')
        auth.clear_failures(data['email'])
        return session(user)


class EmailOnly(serializers.Serializer):
    email = serializers.EmailField()


class PasswordReset(Open):
    throttle_scope = 'reset'

    def post(self, request):
        services.send_reset(read(EmailOnly, request)['email'])
        return Response(status=204)


class Guest(Open):
    throttle_scope = 'guest'

    def post(self, request):
        return session(User.objects.create_user(is_guest=True))


class Logout(APIView):
    def post(self, request):
        token = request.auth
        if token.device:
            token.device.delete()  # Its access on every server goes too
        token.delete()
        return Response(status=204)


class Me(APIView):
    def get(self, request):
        return Response(request.user.as_json())

    def delete(self, request):
        if request.user.is_staff:
            raise PermissionDenied('Remove this person’s staff role in the panel first.')
        request.user.delete()
        return Response(status=204)


class PushRegistration(serializers.Serializer):
    token = serializers.CharField(max_length=4096)
    lang = serializers.ChoiceField(choices=['en', 'sw'], required=False, default='en')


class Push(APIView):
    """Where this phone gets push notifications. Kept with the session, so
    signing out removes it."""

    def put(self, request):
        data = read(PushRegistration, request)
        PushToken.objects.update_or_create(session=request.auth, defaults={'token': data['token'], 'lang': data['lang']})
        return Response(status=204)

    def delete(self, request):
        PushToken.objects.filter(session=request.auth).delete()
        return Response(status=204)


class GoogleOff(APIException):
    status_code = 503
    default_detail = 'Google sign-in isn’t available yet. Use another way to sign in.'


class GoogleToken(serializers.Serializer):
    id_token = serializers.CharField(max_length=4096)


class GoogleLogin(Open):
    """Signs in with the ID token from Google. Finds the account by Google id,
    then by verified email, or makes a new one."""
    throttle_scope = 'google'

    def post(self, request):
        if not google.is_ready():
            raise GoogleOff()
        try:
            sub, email, name = google.verify(read(GoogleToken, request)['id_token'])
        except google.GoogleError:
            raise ValidationError('Google sign-in didn’t work. Please try again.')
        user = User.objects.filter(google_sub=sub).first()
        if user is None:
            user = User.objects.filter(email=email).first()
            if user is not None:
                if user.google_sub:
                    raise ValidationError('That email is linked to a different Google account.')
                user.google_sub = sub
                user.save(update_fields=['google_sub'])
            else:
                user = User.objects.create_user(email=email, name=name, google_sub=sub)
        if not user.is_active:
            raise PermissionDenied('This account is suspended. Contact support.')
        return session(user)
