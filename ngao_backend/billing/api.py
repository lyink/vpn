from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from .models import Plan


class Plans(APIView):
    authentication_classes = []
    permission_classes = [AllowAny]

    def get(self, request):
        return Response([p.as_json() for p in Plan.objects.filter(active=True)])


class Payments(APIView):
    def get(self, request):
        return Response([p.as_json() for p in request.user.payments.select_related('plan')[:100]])
