from django.contrib.auth import authenticate
from rest_framework import serializers
from rest_framework.exceptions import PermissionDenied, ValidationError
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from . import auth, services
from .models import AppToken, User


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
