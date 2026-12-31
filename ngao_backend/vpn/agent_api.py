"""What the agent on each VPN server talks to."""
import ipaddress
from pathlib import Path

from django.conf import settings
from django.http import HttpResponse
from django.urls import path
from django.utils import timezone
from rest_framework import serializers
from rest_framework.authentication import BaseAuthentication
from rest_framework.exceptions import AuthenticationFailed
from rest_framework.permissions import BasePermission
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.models import hash_token

from . import services
from .models import Server, check_key

FILES = Path(__file__).parent / 'agent'


class ServerToken(BaseAuthentication):
    def authenticate(self, request):
        kind, _, raw = request.headers.get('Authorization', '').partition(' ')
        server = Server.objects.filter(token_hash=hash_token(raw.strip())).first() if kind == 'Bearer' and raw else None
        if server is None:
            raise AuthenticationFailed('Unknown server token.')
        return server, None

    def authenticate_header(self, request):
        return 'Bearer'


class IsServer(BasePermission):
    def has_permission(self, request, view):
        return isinstance(request.user, Server)


class PeerReport(serializers.Serializer):
    public_key = serializers.CharField(max_length=44)
    handshake = serializers.IntegerField(min_value=0, max_value=2 ** 33)
    rx = serializers.IntegerField(min_value=0, max_value=2 ** 62)
    tx = serializers.IntegerField(min_value=0, max_value=2 ** 62)


class Report(serializers.Serializer):
    public_key = serializers.CharField(validators=[check_key])
    cpu = serializers.IntegerField(min_value=0, max_value=100)
    digest = serializers.CharField(allow_blank=True, max_length=64)
    peers = PeerReport(many=True, required=False)


class Sync(APIView):
    """The agent calls this every few seconds. The peer list is left out when the
    agent already has it."""
    authentication_classes = [ServerToken]
    permission_classes = [IsServer]

    def post(self, request):
        server = request.user
        form = Report(data=request.data)
        form.is_valid(raise_exception=True)
        data = form.validated_data
        Server.objects.filter(pk=server.pk).update(public_key=data['public_key'], cpu=data['cpu'], last_seen=timezone.now())
        if data.get('peers'):
            services.record_traffic(server, data['peers'])
        peers = services.allowed_peers(server)
        digest = services.digest(peers)
        net = ipaddress.IPv4Network(server.network)
        address = [f'{net[1]}/{net.prefixlen}']
        if server.network6:
            net6 = ipaddress.IPv6Network(server.network6)
            address.append(f'{net6[1]}/{net6.prefixlen}')
        return Response({'address': address, 'port': server.port, 'probe_port': server.probe_port, 'digest': digest,
                         'peers': None if digest == data['digest'] else peers})


def script(request, name):
    text = (FILES / name).read_text().replace('@@PUBLIC_URL@@', settings.PUBLIC_URL)
    return HttpResponse(text, content_type='text/plain; charset=utf-8')


urlpatterns = [
    path('sync/', Sync.as_view()),
    path('install.sh', script, {'name': 'install.sh'}),
    path('ngao_agent.py', script, {'name': 'ngao_agent.py'}),
]
