from django.db import migrations

PLANS = [('day', '1 day', 'Siku 1', 500, 1, False), ('week', '1 week', 'Wiki 1', 2500, 7, True),
         ('month', '1 month', 'Mwezi 1', 8000, 30, True), ('year', '1 year', 'Mwaka 1', 75000, 365, True)]

PRIVACY = """[Draft. Have a lawyer check this before you publish it.]

# What we keep
Your phone number, name and email, if you gave them. When your plan ends and what you paid.
For each phone: a public key and when it last connected.
How much data you used each day, in bytes, for 90 days.

# What we don't keep
The sites and apps you use, or anything you send or receive through the VPN.
The internet addresses you connect from.

# Others involved
Our SMS provider receives your phone number to send sign-in codes.
The app store handles payments you make through it.

# Your choices
You can delete your account in the app under Profile. Payment records stay for accounting, without your name."""

DELETE = """# In the app
Open Profile, then choose Delete account. It takes effect straight away.

# Without the app
Contact support from the phone number or email on your account, and ask us to delete it.

# What is deleted
Your name, phone number, email, devices and data usage. Payment records stay for accounting, without your name.

A subscription bought in an app store must be cancelled there separately."""


def add(apps, schema_editor):
    Plan, Page = apps.get_model('billing', 'Plan'), apps.get_model('panel', 'Page')
    for i, (code, en, sw, price, days, renews) in enumerate(PLANS):
        Plan.objects.get_or_create(code=code, defaults=dict(name_en=en, name_sw=sw, price=price, days=days, renews=renews, position=i))
    for slug, en, sw, body in [('privacy', 'Privacy policy', 'Sera ya faragha', PRIVACY),
                               ('terms', 'Terms and conditions', 'Vigezo na masharti', '[Write your terms here.]'),
                               ('help', 'Help and support', 'Msaada', '[Write your help text here.]'),
                               ('delete-account', 'Delete your account', 'Futa akaunti yako', DELETE)]:
        Page.objects.get_or_create(slug=slug, defaults=dict(title_en=en, title_sw=sw, body_en=body))


class Migration(migrations.Migration):
    dependencies = [('panel', '0001_initial'), ('billing', '0001_initial')]
    operations = [migrations.RunPython(add, migrations.RunPython.noop)]
