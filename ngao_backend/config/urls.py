from django.urls import include, path

from panel import public
from vpn import agent_api

urlpatterns = [
    path('v1/', include('config.api_urls')),
    path('agent/', include(agent_api.urlpatterns)),
    path('panel/', include('panel.urls')),
    path('', include(public.urlpatterns)),
]
handler403 = 'panel.public.error_403'
handler404 = 'panel.public.error_404'
handler500 = 'panel.public.error_500'
