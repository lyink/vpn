import base64
import hashlib
import ipaddress
import secrets
from datetime import datetime, timedelta, timezone as tz

from django.db import IntegrityError, transaction
from django.db.models import Count, F, Q
from django.utils import timezone
from rest_framework.exceptions import APIException, NotFound, PermissionDenied

from accounts.models import User
from panel.models import SiteSettings

from .models import CONNECTED_FOR, DailyUsage, Device, Peer, Server

# A phone that asked but never connected gives its place back after this long,
# and one that stopped connecting after that long.
UNUSED, IDLE = timedelta(minutes=10), timedelta(days=7)


class Busy(APIException):
    status_code = 503
    default_detail = 'This server isn’t available right now. Try another one.'


def with_connected(servers):
    return servers.annotate(connected=Count('peers', filter=Q(peers__last_handshake__gt=timezone.now() - CONNECTED_FOR)))


def used_today(user):
    row = DailyUsage.objects.filter(user=user, day=timezone.localdate()).first()
    return row.bytes if row else 0


def device_limit(user, site):
    return site.premium_devices if user.is_premium else site.free_devices


def _device(user, public_key, site):
    """This phone's device. A plan's oldest idle phone makes room for a new one."""
    device = Device.objects.filter(public_key=public_key).first()
    if device and device.user_id != user.pk:
        device.delete()  # Someone else has signed in on this phone
        device = None
    if device is None:
        others = list(user.devices.order_by('last_used'))
        limit = device_limit(user, site)
        while len(others) >= limit:
            busy = timezone.now() - CONNECTED_FOR
            idle = next((d for d in others if not d.peers.filter(last_handshake__gt=busy).exists()), None)
            if idle is None:
                raise PermissionDenied(f'Your plan covers {limit} connected device{"" if limit == 1 else "s"} at a time. Disconnect another one first.')
            others.remove(idle)
            idle.delete()
        device = Device.objects.create(user=user, public_key=public_key)
    else:
        Device.objects.filter(pk=device.pk).update(last_used=timezone.now())
    return device


def _free_slot(server):
    """The lowest unused address. 0 is the network and 1 is the server."""
    taken = set(server.peers.values_list('slot', flat=True))
    top = ipaddress.IPv4Network(server.network).num_addresses - 2
    return next((n for n in range(2, top + 1) if n not in taken), None)


def make_config(user, token, code, public_key):
    """Gives this phone a place on the server and returns what it needs to connect."""
    site = SiteSettings.load()
    server = with_connected(Server.objects.filter(code=code, active=True)).first()
    if server is None:
        raise NotFound('That server is no longer offered. Pick another one.')
    if server.premium and not user.is_premium:
        raise PermissionDenied('This server is for Premium.')
    if site.free_daily_mb and not user.is_premium and used_today(user) >= site.free_daily_mb * 10 ** 6:
        raise PermissionDenied('You’ve used today’s free data. It starts again at midnight, or upgrade to Premium.')
    if server.simulated or not server.is_online or server.connected >= server.capacity:
        raise Busy()
    for attempt in range(3):
        try:
            with transaction.atomic():
                # One at a time per person and per server, so limits hold.
                User.objects.select_for_update().get(pk=user.pk)
                Server.objects.select_for_update().get(pk=server.pk)
                device = _device(user, public_key, site)
                peer = Peer.objects.filter(server=server, device=device).first()
                if peer:
                    Peer.objects.filter(pk=peer.pk).update(requested=timezone.now())
                else:
                    slot = _free_slot(server)
                    if slot is None:
                        raise Busy()
                    peer = Peer.objects.create(server=server, device=device, slot=slot,
                                               preshared_key=base64.b64encode(secrets.token_bytes(32)).decode())
                type(token).objects.filter(pk=token.pk).update(device=device)
            break
        except IntegrityError:
            if attempt == 2:
                raise Busy()
    return {'addresses': peer.addresses(server), 'dns': [d.strip() for d in server.dns.split(',')],
            'server_public_key': server.public_key, 'preshared_key': peer.preshared_key,
            'endpoint': f'{server.host}:{server.port}', 'allowed_ips': ['0.0.0.0/0', '::/0'], 'keepalive': 25}


def allowed_peers(server):
    """Who may use this server right now. Worked out fresh each time, so an ended
    plan, a used-up allowance or a suspension takes effect within seconds."""
    now = timezone.now()
    peers = server.peers.filter(device__user__is_active=True).filter(
        Q(requested__gt=now - UNUSED) | Q(last_handshake__gt=now - IDLE))
    premium = Q(device__user__premium_until__gt=now)
    if server.premium:
        peers = peers.filter(premium)
    limit = SiteSettings.load().free_daily_mb * 10 ** 6
    if limit:
        over = DailyUsage.objects.filter(day=timezone.localdate(), bytes__gte=limit).values('user')
        peers = peers.filter(premium | ~Q(device__user__in=over))
    return [{'public_key': p.device.public_key, 'preshared_key': p.preshared_key, 'allowed_ips': p.addresses(server)}
            for p in peers.select_related('device').order_by('slot')]


def digest(peers):
    return hashlib.sha256(repr(peers).encode()).hexdigest()


@transaction.atomic
def record_traffic(server, reports):
    """Adds what is new since the agent's last report to each person's day."""
    by_key = {r['public_key']: r for r in reports}
    peers = {p.device.public_key: p for p in server.peers.select_related('device').filter(device__public_key__in=by_key)}
    changed, added = [], {}
    for key, peer in peers.items():
        r = by_key[key]
        new = 0
        for field, value in (('received', r['rx']), ('sent', r['tx'])):
            before = getattr(peer, field)
            new += value - before if value >= before else value  # Lower means the counter restarted
            setattr(peer, field, value)
        shake = datetime.fromtimestamp(r['handshake'], tz.utc) if r['handshake'] else None
        if new or shake != peer.last_handshake:
            # Never let a wrong clock on the server put someone in the future.
            peer.last_handshake = min(shake, timezone.now()) if shake else peer.last_handshake
            changed.append(peer)
        if new:
            added[peer.device.user_id] = added.get(peer.device.user_id, 0) + new
    Peer.objects.bulk_update(changed, ['received', 'sent', 'last_handshake'], batch_size=500)
    today = timezone.localdate()
    DailyUsage.objects.bulk_create([DailyUsage(user_id=u, day=today) for u in added], ignore_conflicts=True)
    for user, amount in added.items():
        DailyUsage.objects.filter(user_id=user, day=today).update(bytes=F('bytes') + amount)
