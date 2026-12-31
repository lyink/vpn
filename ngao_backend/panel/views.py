import csv
from datetime import timedelta
from functools import wraps

from django.contrib import messages
from django.contrib.auth import authenticate, login, logout
from django.core.exceptions import PermissionDenied
from django.core.paginator import Paginator
from django.db.models import Q, Sum
from django.http import StreamingHttpResponse
from django.shortcuts import get_object_or_404, redirect, render
from django.utils import timezone
from django.utils.http import url_has_allowed_host_and_scheme
from django.views.decorators.http import require_GET, require_POST

from accounts import auth, services as account_services, sms
from accounts.models import User
from billing import services as billing
from billing.models import Payment, Plan
from vpn.models import CONNECTED_FOR, DailyUsage, Peer, Server
from vpn.services import device_limit, used_today, with_connected

from .forms import (EmailForm, GrantForm, LoginForm, PageForm, PaymentForm, PlanForm, ServerForm, SettingsForm,
                    StaffForm)
from .models import Activity, Page, SiteSettings, note


def staff(role=User.SUPPORT):
    """Lets in people whose role is at least this one."""
    def wrap(view):
        @wraps(view)
        def inner(request, *args, **kwargs):
            if not request.user.is_authenticated:
                return redirect(f'/panel/login/?next={request.path}')
            if not request.user.can(role):
                raise PermissionDenied
            return view(request, *args, **kwargs)
        return inner
    return wrap


def paged(request, rows, size=25):
    page = Paginator(rows, size).get_page(request.GET.get('page'))
    query = request.GET.copy()
    query.pop('page', None)
    page.query = query.urlencode()
    return page


# Signing in

def sign_in(request):
    if request.user.is_authenticated and request.user.is_staff:
        return redirect('panel:overview')
    form = LoginForm(request.POST or None)
    if form.is_valid():
        email = form.cleaned_data['email']
        user = None if auth.locked(email) else authenticate(request, username=email, password=form.cleaned_data['password'])
        if user and user.is_staff:
            auth.clear_failures(email)
            login(request, user)
            goto = request.GET.get('next', '')
            safe = url_has_allowed_host_and_scheme(goto, {request.get_host()}, request.is_secure())
            return redirect(goto if safe else 'panel:overview')
        locked = auth.locked(email)
        if not locked:
            auth.count_failure(email)
        form.add_error(None, 'Too many tries. Wait 15 minutes, or reset your password.' if locked
                       else 'That email and password don’t match a staff account.')
    return render(request, 'panel/login.html', {'form': form})


@require_POST
def sign_out(request):
    logout(request)
    return redirect('panel:login')


def forgot(request):
    form = EmailForm(request.POST or None)
    if form.is_valid():
        email = form.cleaned_data['email']
        # The same answer either way, and at most one email every few minutes.
        if auth.cache.add('reset:' + auth.hash_token(email.lower()), 1, 180):
            account_services.send_reset(email)
        return render(request, 'panel/forgot.html', {'sent': True})
    return render(request, 'panel/forgot.html', {'form': form})


# Overview

def attention(servers, user):
    """Things that need someone, most urgent first."""
    out = [(f'{s} is offline. Last heard from {timezone.localtime(s.last_seen):%d %b at %H:%M}.', 'panel:server', s.pk)
           for s in servers if s.status == 'offline']
    if not sms.is_ready():
        out.append(('Sign-in codes aren’t being sent by SMS. Add your gateway details to the server’s settings.', None, None))
    out += [(f'{s} is waiting for its agent.', 'panel:server', s.pk) for s in servers if s.status == 'new']
    out += [(f'{s} is nearly full: {s.connected} of {s.capacity}.', 'panel:server', s.pk)
            for s in servers if s.status == 'online' and s.connected >= s.capacity * .9]
    if user.can(User.MANAGER):
        drafts = [p.title_en for p in Page.objects.filter(published=False)]
        if drafts:
            out.append((f'Not published yet: {", ".join(drafts)}.', 'panel:pages', None))
    return out


@staff()
def overview(request):
    now, today = timezone.now(), timezone.localdate()
    servers = list(with_connected(Server.objects.all()))
    for s in servers:
        s.load_now = s.load(s.connected)
    days = [today - timedelta(days=n) for n in range(13, -1, -1)]
    totals = dict(DailyUsage.objects.filter(day__gte=days[0]).values_list('day').annotate(Sum('bytes')))
    month = timezone.localtime().replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    return render(request, 'panel/overview.html', {
        'servers': servers,
        'online': sum(s.status == 'online' for s in servers),
        'connected': Peer.objects.filter(last_handshake__gt=now - CONNECTED_FOR).count(),
        'people': User.objects.filter(is_guest=False, role='').count(),
        'guests': User.objects.filter(is_guest=True).count(),
        'new': User.objects.filter(joined__gt=now - timedelta(days=7), role='').count(),
        'premium': User.objects.premium().count(),
        'revenue': Payment.objects.filter(status=Payment.PAID, created__gte=month).aggregate(s=Sum('amount'))['s'] or 0,
        'traffic': [(d, totals.get(d, 0)) for d in days],
        'payments': Payment.objects.select_related('user', 'plan')[:5],
        'attention': attention(servers, request.user),
    })


# People

@staff()
def people(request):
    rows = User.objects.all()
    q, show = request.GET.get('q', '').strip(), request.GET.get('show', '')
    if q:
        match = Q(name__icontains=q) | Q(email__icontains=q)
        digits = q.replace(' ', '').lstrip('+').lstrip('0')
        if digits.isdigit():
            match |= Q(phone__contains=digits)
            if len(digits) < 10:
                match |= Q(pk=int(digits))
        rows = rows.filter(match)
    now = timezone.now()
    rows = {
        'premium': rows.filter(premium_until__gt=now),
        'free': rows.filter(is_guest=False, role='').exclude(premium_until__gt=now),
        'guests': rows.filter(is_guest=True),
        'suspended': rows.filter(is_active=False),
    }.get(show, rows)
    return render(request, 'panel/people.html', {
        'page': paged(request, rows), 'q': q, 'show': show,
        'filters': [('', 'Everyone'), ('premium', 'Premium'), ('free', 'Free'), ('guests', 'Guests'), ('suspended', 'Suspended')]})


@staff()
def person(request, pk):
    who = get_object_or_404(User, pk=pk)
    today, site = timezone.localdate(), SiteSettings.load()
    devices = who.devices.prefetch_related('peers__server')
    live = timezone.now() - CONNECTED_FOR
    for d in devices:
        d.live = next((p.server for p in d.peers.all() if p.last_handshake and p.last_handshake > live), None)
    return render(request, 'panel/person.html', {
        'who': who, 'devices': devices, 'device_limit': device_limit(who, site), 'grant': GrantForm(),
        'today': used_today(who), 'daily_limit': 0 if who.is_premium else site.free_daily_mb * 10 ** 6,
        'month': who.usage.filter(day__gte=today.replace(day=1)).aggregate(s=Sum('bytes'))['s'] or 0,
        'payments': who.payments.select_related('plan'), 'can_edit': editable(request.user, who)})


def editable(staff_user, who):
    """Staff accounts are changed on the Staff page, by an owner."""
    return not who.is_staff or staff_user.can(User.OWNER) and who != staff_user


@staff()
@require_POST
def person_action(request, pk, action):
    who = get_object_or_404(User, pk=pk)
    if not editable(request.user, who):
        raise PermissionDenied
    back = redirect('panel:person', pk)
    if action == 'suspend':
        who.is_active = False
        who.save(update_fields=['is_active'])
        text = f'Suspended {who}'
    elif action == 'restore':
        who.is_active = True
        who.save(update_fields=['is_active'])
        text = f'Restored {who}'
    elif action == 'device':
        device = get_object_or_404(who.devices, pk=request.POST.get('device'))
        device.tokens.all().delete()
        device.delete()
        text = f'Removed a device from {who}'
    elif not request.user.can(User.MANAGER):
        raise PermissionDenied
    elif action == 'grant':
        form = GrantForm(request.POST)
        if not form.is_valid():
            messages.error(request, 'Give the number of days and a reason.')
            return back
        billing.add_days(who, form.cleaned_data['days'])
        text = f'Gave {who} {form.cleaned_data["days"]} days of Premium: {form.cleaned_data["reason"]}'
    elif action == 'end-premium':
        who.premium_until = None
        who.save(update_fields=['premium_until'])
        text = f'Ended Premium for {who}'
    elif action == 'delete':
        text = f'Deleted account {who.pk}'
        who.delete()
        back = redirect('panel:people')
    else:
        raise PermissionDenied
    note(request, text)
    messages.success(request, text)
    return back


# Servers

@staff()
def servers(request):
    rows = list(with_connected(Server.objects.all()))
    for s in rows:
        s.load_now = s.load(s.connected)
    return render(request, 'panel/servers.html', {'servers': rows})


@staff()
def server(request, pk):
    row = get_object_or_404(with_connected(Server.objects.all()), pk=pk)
    row.load_now = row.load(row.connected)
    tokens = request.session.get('new_tokens', {})
    token = tokens.pop(str(pk), None)  # Shown once
    if token:
        request.session['new_tokens'] = tokens
    return render(request, 'panel/server.html', {'server': row, 'token': token, 'places': row.peers.count(),
                                                 'public_url': account_services.settings.PUBLIC_URL})


def show_token(request, row):
    request.session['new_tokens'] = {**request.session.get('new_tokens', {}), str(row.pk): row.new_token()}


@staff(User.MANAGER)
def server_edit(request, pk=None):
    row = get_object_or_404(Server, pk=pk) if pk else None
    form = ServerForm(request.POST or None, instance=row)
    if form.is_valid():
        saved = form.save()
        if not row:
            show_token(request, saved)
        note(request, f'{"Changed" if row else "Added"} server {saved.code}')
        messages.success(request, 'Server saved.' if row else 'Server added. Now install the agent on it.')
        return redirect('panel:server', saved.pk)
    return render(request, 'panel/server_form.html', {'form': form, 'server': row})


@staff(User.MANAGER)
@require_POST
def server_action(request, pk, action):
    row = get_object_or_404(Server, pk=pk)
    if action == 'token':
        show_token(request, row)
        note(request, f'Made a new token for server {row.code}')
        messages.success(request, 'New token made. The old one no longer works.')
        return redirect('panel:server', pk)
    if action == 'delete':
        note(request, f'Deleted server {row.code}')
        row.delete()
        messages.success(request, 'Server deleted.')
        return redirect('panel:servers')
    raise PermissionDenied


# Plans and payments

@staff()
def plans(request):
    return render(request, 'panel/plans.html', {'plans': Plan.objects.all()})


@staff(User.MANAGER)
def plan_edit(request, pk=None):
    row = get_object_or_404(Plan, pk=pk) if pk else None
    form = PlanForm(request.POST or None, instance=row)
    if form.is_valid():
        saved = form.save()
        note(request, f'{"Changed" if row else "Added"} plan {saved.code}: TZS {saved.price:,} for {saved.days} days')
        messages.success(request, 'Plan saved.')
        return redirect('panel:plans')
    return render(request, 'panel/form.html', {'form': form, 'title': f'Change {row}' if row else 'Add a plan',
                                               'back': 'panel:plans', 'button': 'Save plan'})


def _payments(request):
    rows = Payment.objects.select_related('user', 'plan', 'recorded_by')
    q, status = request.GET.get('q', '').strip(), request.GET.get('status', '')
    if q:
        rows = rows.filter(Q(reference__icontains=q) | Q(user__name__icontains=q) | Q(user__phone__contains=q.lstrip('0')) | Q(user__email__icontains=q))
    if status in (Payment.PAID, Payment.REFUNDED):
        rows = rows.filter(status=status)
    return rows, q, status


@staff()
def payments(request):
    rows, q, status = _payments(request)
    return render(request, 'panel/payments.html', {
        'page': paged(request, rows), 'q': q, 'status': status,
        'paid': rows.filter(status=Payment.PAID).aggregate(s=Sum('amount'))['s'] or 0,
        'filters': [('', 'All'), ('paid', 'Paid'), ('refunded', 'Refunded')]})


class Echo:
    def write(self, value):
        return value


def safe_cell(value):
    """Stops a spreadsheet from running text that starts like a formula."""
    text = str(value)
    return "'" + text if text[:1] in '=+-@\t\r' else text


@staff(User.MANAGER)
@require_GET
def payments_csv(request):
    rows, _, _ = _payments(request)
    writer = csv.writer(Echo())

    def lines():
        yield '\ufeff' + writer.writerow(['Date', 'Person', 'Plan', 'Amount TZS', 'Method', 'Reference', 'Status'])
        for p in rows.iterator(500):
            yield writer.writerow([timezone.localtime(p.created).strftime('%Y-%m-%d %H:%M'),
                                   safe_cell(p.user or 'Deleted account'), safe_cell(p.plan), p.amount,
                                   p.get_method_display(), safe_cell(p.reference), p.get_status_display()])
    note(request, 'Downloaded payments')
    return StreamingHttpResponse(lines(), content_type='text/csv; charset=utf-8', headers={
        'Content-Disposition': f'attachment; filename="ngaovpn-payments-{timezone.localdate()}.csv"'})


@staff(User.MANAGER)
def payment_add(request, pk):
    who = get_object_or_404(User, pk=pk)
    form = PaymentForm(request.POST or None, instance=Payment(user=who, recorded_by=request.user))
    if form.is_valid():
        payment = form.save(commit=False)
        billing.record_payment(payment)
        note(request, f'Recorded TZS {payment.amount:,} from {who} ({payment.reference})')
        messages.success(request, f'Payment recorded. Premium now runs until {timezone.localtime(who.premium_until):%d %B %Y}.')
        return redirect('panel:person', pk)
    return render(request, 'panel/form.html', {'form': form, 'title': f'Record a payment from {who}', 'button': 'Record payment',
                                               'back': 'panel:person', 'back_pk': pk,
                                               'intro': 'Only record money you have received. Premium starts straight away.'})


@staff(User.MANAGER)
@require_POST
def payment_refund(request, pk):
    row = get_object_or_404(Payment.objects.select_related('user', 'plan'), pk=pk)
    if billing.refund(row):
        note(request, f'Marked {row.reference} (TZS {row.amount:,}) as refunded')
        messages.success(request, f'Marked as refunded, and {row.days} days of Premium taken back. Send the money yourself.')
    return redirect(request.POST.get('back') if request.POST.get('back', '').startswith('/panel/') else 'panel:payments')


# Pages, activity, settings and staff

@staff(User.MANAGER)
def pages(request):
    return render(request, 'panel/pages.html', {'pages': Page.objects.all()})


@staff(User.MANAGER)
def page_edit(request, pk):
    row = get_object_or_404(Page, pk=pk)
    form = PageForm(request.POST or None, instance=row)
    if form.is_valid():
        form.save()
        note(request, f'Changed the page {row.slug}')
        messages.success(request, 'Page saved.')
        return redirect('panel:pages')
    return render(request, 'panel/form.html', {'form': form, 'title': row.title_en, 'back': 'panel:pages', 'button': 'Save page', 'wide': True})


@staff(User.MANAGER)
def activity(request):
    return render(request, 'panel/activity.html', {'page': paged(request, Activity.objects.all(), 50)})


@staff(User.OWNER)
def site_settings(request):
    form = SettingsForm(request.POST or None, instance=SiteSettings.load())
    if form.is_valid():
        form.save()
        if form.changed_data:
            note(request, 'Changed settings: ' + ', '.join(form.fields[f].label for f in form.changed_data))
        messages.success(request, 'Settings saved.')
        return redirect('panel:settings')
    return render(request, 'panel/form.html', {'form': form, 'title': 'Settings', 'button': 'Save settings'})


@staff(User.OWNER)
def staff_list(request):
    form = StaffForm(request.POST or None)
    if form.is_valid():
        email = form.cleaned_data['email'].lower()
        who = User.objects.filter(email=email).first()
        if who and who.is_staff:
            form.add_error('email', 'This person is already on the staff.')
        else:
            if who is None:
                who = User.objects.create_user(email=email, name=form.cleaned_data['name'])
            who.role = form.cleaned_data['role']
            who.save(update_fields=['role'])
            account_services.send_reset(email)
            note(request, f'Made {who} {who.get_role_display().lower()}')
            messages.success(request, f'{who} added. We emailed them a link to choose a password.')
            return redirect('panel:staff')
    return render(request, 'panel/staff.html', {'form': form, 'people': User.objects.exclude(role='').order_by('name')})


@staff(User.OWNER)
@require_POST
def staff_role(request, pk):
    who = get_object_or_404(User.objects.exclude(role=''), pk=pk)
    role = request.POST.get('role', '')
    if who == request.user:
        messages.error(request, 'Ask another owner to change your own role.')
    elif role in ['', User.SUPPORT, User.MANAGER, User.OWNER]:
        who.role = role
        who.save(update_fields=['role'])
        text = f'Made {who} {who.get_role_display().lower()}' if role else f'Removed {who} from the staff'
        note(request, text)
        messages.success(request, text)
    return redirect('panel:staff')
