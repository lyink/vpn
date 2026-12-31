from django.core.exceptions import ValidationError as BadValue
from django.shortcuts import get_object_or_404
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from panel.models import SiteSettings

from . import services
from .models import Server, check_key


class Servers(APIView):
    def get(self, request):
        servers = services.with_connected(Server.objects.online().filter(active=True))
        return Response([s.as_json(s.connected) for s in servers if s.connected < s.capacity])


class Config(APIView):
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = 'config'

    def post(self, request, code):
        key = request.data.get('public_key') if isinstance(request.data, dict) else None
        try:
            check_key(key if isinstance(key, str) else '')
        except BadValue:
            raise ValidationError('This phone sent a key we can’t use. Reinstall the app.')
        return Response(services.make_config(request.user, request.auth, code, key))


class Usage(APIView):
    def get(self, request):
        limit = SiteSettings.load().free_daily_mb * 10 ** 6
        return Response({'today': services.used_today(request.user),
                         'daily_limit': None if request.user.is_premium or not limit else limit})


class Devices(APIView):
    def get(self, request):
        return Response([{'id': d.pk, 'this_phone': d.pk == request.auth.device_id, 'added': d.created.isoformat(),
                          'last_used': d.last_used.isoformat()} for d in request.user.devices.all()])


class DeviceDetail(APIView):
    def delete(self, request, pk):
        device = get_object_or_404(request.user.devices, pk=pk)
        device.tokens.exclude(pk=request.auth.pk).delete()  # Signs that phone out too
        device.delete()
        return Response(status=204)
