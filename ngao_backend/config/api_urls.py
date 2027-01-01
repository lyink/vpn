"""Everything the phone app calls. docs/API.md in the app describes each one."""
from django.urls import path

from accounts import api as accounts
from billing import api as billing
from panel import public
from vpn import api as vpn

urlpatterns = [
    path('auth/otp/', accounts.SendCode.as_view()),
    path('auth/otp/verify/', accounts.VerifyCode.as_view()),
    path('auth/login/', accounts.Login.as_view()),
    path('auth/password-reset/', accounts.PasswordReset.as_view()),
    path('auth/guest/', accounts.Guest.as_view()),
    path('auth/google/', accounts.GoogleLogin.as_view()),
    path('auth/logout/', accounts.Logout.as_view()),
    path('me/', accounts.Me.as_view()),
    path('push/', accounts.Push.as_view()),
    path('servers/', vpn.Servers.as_view()),
    path('servers/<slug:code>/config/', vpn.Config.as_view()),
    path('usage/', vpn.Usage.as_view()),
    path('devices/', vpn.Devices.as_view()),
    path('devices/<int:pk>/', vpn.DeviceDetail.as_view()),
    path('payments/', billing.Payments.as_view()),
    path('plans/', billing.Plans.as_view()),
    path('pages/<slug:slug>/', public.PageApi.as_view()),
]
