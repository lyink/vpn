"""Pages that need no sign-in: text pages, password reset and errors."""
from django.contrib.auth import views as auth_views
from django.http import JsonResponse
from django.shortcuts import get_object_or_404, render
from django.urls import path, reverse_lazy
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.auth import clear_failures

from .models import Page, SiteSettings


def home(request):
    return render(request, 'public/home.html', {'pages': Page.objects.filter(published=True)})


def page(request, slug):
    row = get_object_or_404(Page, slug=slug, published=True)
    sw = request.GET.get('lang') == 'sw'
    return render(request, 'public/page.html', {
        'title': row.title_sw if sw else row.title_en, 'body': (sw and row.body_sw) or row.body_en, 'page': row,
        'sw': sw, 'site': SiteSettings.load()})


class PageApi(APIView):
    authentication_classes = []
    permission_classes = [AllowAny]

    def get(self, request, slug):
        row = get_object_or_404(Page, slug=slug, published=True)
        return Response({'title_en': row.title_en, 'title_sw': row.title_sw, 'body_en': row.body_en,
                         'body_sw': row.body_sw or row.body_en})


class Reset(auth_views.PasswordResetConfirmView):
    template_name = 'public/reset.html'
    success_url = reverse_lazy('reset_done')

    def form_valid(self, form):
        response = super().form_valid(form)
        # Whoever knew the old password is signed out everywhere.
        self.user.tokens.all().delete()
        clear_failures(self.user.email)
        return response


def health(request):
    Page.objects.exists()  # Fails if the database is away
    return JsonResponse({'ok': True})


def _error(request, status, title, text):
    if request.path.startswith(('/v1/', '/agent/')):
        return JsonResponse({'detail': text}, status=status)
    return render(request, 'public/error.html', {'title': title, 'text': text}, status=status)


def error_403(request, exception=None):
    return _error(request, 403, 'You can’t open this', 'Your role doesn’t include this page. Ask an owner if you need it.')


def error_404(request, exception=None):
    return _error(request, 404, 'Nothing here', 'This page doesn’t exist, or it has moved.')


def error_500(request):
    return _error(request, 500, 'Something broke', 'The problem is on our side. Try again in a minute.')


urlpatterns = [
    path('', home, name='home'),
    path('health/', health),
    path('reset/done/', auth_views.PasswordResetCompleteView.as_view(template_name='public/reset_done.html'), name='reset_done'),
    path('reset/<uidb64>/<token>/', Reset.as_view(), name='reset'),
    path('<slug:slug>/', page, name='page'),
]
