from django import forms
from django.core.exceptions import ValidationError

from accounts.models import User
from billing.models import Payment, Plan
from vpn.models import Server

from .models import Page, SiteSettings


class LoginForm(forms.Form):
    email = forms.EmailField(widget=forms.EmailInput(attrs={'autocomplete': 'username', 'autofocus': True}))
    password = forms.CharField(strip=False, widget=forms.PasswordInput(attrs={'autocomplete': 'current-password'}))


class EmailForm(forms.Form):
    email = forms.EmailField(widget=forms.EmailInput(attrs={'autocomplete': 'username', 'autofocus': True}))


class ServerForm(forms.ModelForm):
    class Meta:
        model = Server
        fields = ['city', 'country_en', 'country_sw', 'country_code', 'latitude', 'longitude', 'code',
                  'host', 'port', 'probe_port', 'network', 'network6', 'dns', 'capacity',
                  'premium', 'recommended', 'active']
    groups = [
        ('Where it is', ['city', 'country_en', 'country_sw', 'country_code', 'latitude', 'longitude']),
        ('How to reach it', ['code', 'host', 'port', 'probe_port']),
        ('Inside the tunnel', ['network', 'network6', 'dns', 'capacity']),
        ('In the app', ['premium', 'recommended', 'active']),
    ]

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        if self.instance.pk:
            self.fields['code'].disabled = True
            if self.instance.peers.exists():
                for name in ('network', 'network6'):
                    self.fields[name].disabled = True
                    self.fields[name].help_text = 'Phones already have addresses here, so this can’t change.'

    def clean_country_code(self):
        return self.cleaned_data['country_code'].upper()

    def sections(self):
        return [(title, [self[name] for name in names]) for title, names in self.groups]


class PlanForm(forms.ModelForm):
    class Meta:
        model = Plan
        fields = ['name_en', 'name_sw', 'code', 'price', 'days', 'renews', 'position', 'active']

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields['days'].min_value = 1
        self.fields['code'].help_text = 'Such as month. The app uses it, so it can’t change later.'
        if self.instance.pk:
            self.fields['code'].disabled = True

    def clean_days(self):
        if self.cleaned_data['days'] < 1:
            raise ValidationError('Use at least 1 day.')
        return self.cleaned_data['days']


class PaymentForm(forms.ModelForm):
    class Meta:
        model = Payment
        fields = ['plan', 'amount', 'method', 'reference']
        help_texts = {'reference': 'The transaction number from the message or statement.'}

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields['plan'].queryset = Plan.objects.filter(active=True)
        self.fields['plan'].empty_label = 'Choose a plan'
        self.fields['amount'].required = False
        self.fields['amount'].help_text = 'Leave empty to use the plan’s price.'

    def clean(self):
        data = super().clean()
        if data.get('amount') is None and data.get('plan'):
            data['amount'] = data['plan'].price
        return data


class GrantForm(forms.Form):
    days = forms.IntegerField(label='Days to add', min_value=1, max_value=3650, initial=30)
    reason = forms.CharField(max_length=120)


class PageForm(forms.ModelForm):
    class Meta:
        model = Page
        fields = ['title_en', 'body_en', 'title_sw', 'body_sw', 'published']
        widgets = {'body_en': forms.Textarea(attrs={'rows': 16}), 'body_sw': forms.Textarea(attrs={'rows': 16})}


class SettingsForm(forms.ModelForm):
    class Meta:
        model = SiteSettings
        fields = ['free_daily_mb', 'free_devices', 'premium_devices', 'support_email', 'support_phone']

    def clean(self):
        data = super().clean()
        for name in ('free_devices', 'premium_devices'):
            if data.get(name) == 0:
                self.add_error(name, 'Use at least 1.')
        return data


class StaffForm(forms.Form):
    name = forms.CharField(max_length=80)
    email = forms.EmailField()
    role = forms.ChoiceField(choices=User.ROLES[::-1], widget=forms.RadioSelect, initial=User.SUPPORT)
