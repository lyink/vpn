#!/usr/bin/env python3
"""NgaoVPN server agent. Keeps this machine's WireGuard peers matched to the panel.

It sends the panel: this server's public key, how busy the CPU is, and for each
peer its key, last handshake time and byte counts. It never sends the addresses
people connect from, and it never looks at their traffic.
"""
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

URL = os.environ.get('NGAO_URL', '').rstrip('/')
TOKEN = os.environ.get('NGAO_TOKEN', '')
KEY_FILE = os.environ.get('NGAO_KEY_FILE', '/etc/ngao/private.key')
# The last answer from the panel, so that a restart with the panel down still
# brings everyone back. It holds preshared keys, so only root can read it.
STATE_FILE = os.environ.get('NGAO_STATE_FILE', '/etc/ngao/state.json')
IFACE = 'ngao0'
EVERY, REPORT_EVERY = 3, 15


def run(*command, stdin=None):
    done = subprocess.run(command, input=stdin, capture_output=True, text=True)
    if done.returncode:
        raise RuntimeError(f'{" ".join(command[:3])}: {done.stderr.strip()}')
    return done.stdout


def private_key():
    if not os.path.exists(KEY_FILE):
        os.makedirs(os.path.dirname(KEY_FILE), mode=0o700, exist_ok=True)
        with open(os.open(KEY_FILE, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), 'w') as f:
            f.write(run('wg', 'genkey'))
    with open(KEY_FILE) as f:
        return f.read().strip()


def cpu():
    return min(100, round(os.getloadavg()[0] * 100 / (os.cpu_count() or 1)))


def traffic():
    """Columns of "wg show dump": key, preshared key, endpoint, allowed IPs,
    handshake, received, sent, keepalive. The endpoint is left out on purpose."""
    out = []
    for line in run('wg', 'show', IFACE, 'dump').splitlines()[1:]:
        c = line.split('\t')
        out.append({'public_key': c[0], 'handshake': int(c[4]), 'rx': int(c[5]), 'tx': int(c[6])})
    return out


def firewall(networks):
    """Shares the internet with people on the VPN, keeps them apart from each
    other and from private networks, and blocks outgoing mail spam."""
    nat = '\n'.join(f'    {"ip6" if ":" in n else "ip"} saddr {n} oifname != "{IFACE}" masquerade' for n in networks)
    return f'''table inet ngao
delete table inet ngao
table inet ngao {{
  chain forward {{
    type filter hook forward priority -10; policy accept;
    iifname "{IFACE}" oifname "{IFACE}" drop
    iifname "{IFACE}" ip daddr {{ 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16 }} drop
    iifname "{IFACE}" ip6 daddr {{ fc00::/7, fe80::/10 }} drop
    iifname "{IFACE}" tcp dport 25 drop
    tcp flags syn tcp option maxseg size set rt mtu
  }}
  chain postrouting {{
    type nat hook postrouting priority srcnat; policy accept;
{nat}
  }}
}}
'''


def ufw_active():
    # Set by tests/netns/run.sh: UFW's files belong to the host, not to a test namespace.
    if os.environ.get('NGAO_NO_UFW') or not shutil.which('ufw'):
        return False
    done = subprocess.run(['ufw', 'status'], capture_output=True, text=True)
    return done.returncode == 0 and 'Status: active' in done.stdout


def open_ufw(port, probe_port):
    """UFW drops forwarded and incoming traffic by default, and a drop in its
    chains can't be undone from ours. So open the two ports and let traffic
    from the VPN be forwarded. Our own table still keeps people apart and
    away from private networks, because a packet has to pass both."""
    if not ufw_active():
        return
    for rule in ([f'{int(port)}/udp'], [f'{int(probe_port)}/tcp'], ['route', 'allow', 'in', 'on', IFACE]):
        command = ['ufw'] + (rule if rule[0] == 'route' else ['allow'] + rule) + ['comment', 'NgaoVPN']
        run(*command)


def addresses():
    """The addresses ngao0 has now, such as {'10.8.0.1/20'}."""
    out = run('ip', '-o', 'address', 'show', 'dev', IFACE)
    return {line.split()[3] for line in out.splitlines() if len(line.split()) > 3 and line.split()[2] in ('inet', 'inet6')
            and not line.split()[3].startswith('fe80:')}


def set_up(address, port, probe_port):
    if subprocess.run(['ip', 'link', 'show', IFACE], capture_output=True).returncode:
        run('ip', 'link', 'add', IFACE, 'type', 'wireguard')
    # Only when they differ, so restarting the agent doesn't interrupt anyone.
    if addresses() != set(address):
        run('ip', 'address', 'flush', 'dev', IFACE)
        for a in address:
            run('ip', 'address', 'add', a, 'dev', IFACE)
    run('wg', 'set', IFACE, 'listen-port', str(port), 'private-key', KEY_FILE)
    run('ip', 'link', 'set', IFACE, 'up')
    run('nft', '-f', '-', stdin=firewall(address))
    open_ufw(port, probe_port)


KEY = re.compile(r'[A-Za-z0-9+/]{43}=')
IPS = re.compile(r'[0-9A-Fa-f.:]+/\d{1,3}')


def apply(peers, port):
    lines = ['[Interface]', f'PrivateKey = {private_key()}', f'ListenPort = {int(port)}']
    for p in peers:
        if not (KEY.fullmatch(p['public_key']) and KEY.fullmatch(p['preshared_key'])
                and all(IPS.fullmatch(a) for a in p['allowed_ips'])):
            raise ValueError('The panel sent a peer that makes no sense')
        lines += ['', '[Peer]', f'PublicKey = {p["public_key"]}', f'PresharedKey = {p["preshared_key"]}',
                  f'AllowedIPs = {", ".join(p["allowed_ips"])}']
    # A temporary file only root can read, removed straight after.
    with tempfile.NamedTemporaryFile('w', suffix='.conf') as f:
        f.write('\n'.join(lines) + '\n')
        f.flush()
        # syncconf changes only what differs, so connected people stay connected.
        run('wg', 'syncconf', IFACE, f.name)


def answer_speed_checks(port):
    """Accepts and closes connections, so that the app can time them. A busy
    port only costs the response-time check, never the VPN itself."""
    try:
        listener = socket.create_server(('', port), backlog=128)
    except OSError as e:
        print(f'Response-time port {port} is busy, so the app will show no time for this server: {e}', flush=True)
        return

    def loop():
        while True:
            try:
                listener.accept()[0].close()
            except OSError:
                time.sleep(.1)
    threading.Thread(target=loop, daemon=True).start()


def sync(body):
    request = urllib.request.Request(f'{URL}/agent/sync/', data=json.dumps(body).encode(), headers={
        'Authorization': f'Bearer {TOKEN}', 'Content-Type': 'application/json'})
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.load(response)


def save_state(answer):
    state = {k: answer[k] for k in ('address', 'port', 'probe_port', 'digest', 'peers')}
    temp = STATE_FILE + '.new'
    with open(os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), 'w') as f:
        json.dump(state, f)
    os.replace(temp, STATE_FILE)


def load_state():
    try:
        with open(STATE_FILE) as f:
            state = json.load(f)
        return state if isinstance(state.get('peers'), list) else None
    except (OSError, ValueError, AttributeError):
        return None


def main():
    if not URL or not TOKEN:
        sys.exit('Set NGAO_URL and NGAO_TOKEN.')
    public = run('wg', 'pubkey', stdin=private_key()).strip()
    digest, shape, probe, reported, trouble = '', None, None, 0.0, ''
    print('NgaoVPN agent started', flush=True)
    saved = load_state()
    if saved:
        # Bring the last known peers back before asking the panel, which may be down.
        try:
            set_up(saved['address'], saved['port'], saved['probe_port'])
            shape = (saved['address'], saved['port'], saved['probe_port'])
            apply(saved['peers'], saved['port'])
            answer_speed_checks(saved['probe_port'])
            probe, digest = saved['probe_port'], saved['digest']
            print(f'Restored {len(saved["peers"])} peers from the last answer', flush=True)
        except (OSError, RuntimeError, ValueError, KeyError) as e:
            print(f'Could not restore the last answer: {e}', flush=True)
    while True:
        try:
            body = {'public_key': public, 'cpu': cpu(), 'digest': digest}
            report = shape is not None and time.monotonic() - reported >= REPORT_EVERY
            if report:
                body['peers'] = traffic()
            answer = sync(body)
            if report:
                reported = time.monotonic()
            if (answer['address'], answer['port'], answer['probe_port']) != shape:
                set_up(answer['address'], answer['port'], answer['probe_port'])
                shape = (answer['address'], answer['port'], answer['probe_port'])
            if probe is None:
                answer_speed_checks(answer['probe_port'])
                probe = answer['probe_port']
            if answer['peers'] is not None:
                apply(answer['peers'], answer['port'])
                digest = answer['digest']
                save_state(answer)
            if trouble:
                print('Working again', flush=True)
            trouble = ''
        except (OSError, RuntimeError, ValueError, KeyError) as e:
            # The panel being away must not cut anyone off: keep the peers we have.
            if str(e) != trouble:
                print(f'Problem, will keep trying: {e}', flush=True)
            trouble = str(e)
        time.sleep(EVERY)


def check():
    """Looks at everything this server needs, and says how to fix what is wrong.
    Prints no keys and no tokens. Exits 1 if anything failed."""
    problems = 0

    def say(ok, what, fix=''):
        nonlocal problems
        print(f'{"ok  " if ok else "FAIL"}  {what}' + ('' if ok or not fix else f'\n      Fix: {fix}'))
        problems += 0 if ok else 1

    def out(*command):
        done = subprocess.run(command, capture_output=True, text=True)
        return done.returncode, done.stdout

    say(bool(URL and TOKEN), 'NGAO_URL and NGAO_TOKEN are set', 'Run install.sh again with NGAO_TOKEN from the panel.')
    say(os.path.exists(KEY_FILE) and (os.stat(KEY_FILE).st_mode & 0o077) == 0,
        'Private key exists and only root can read it', f'chmod 600 {KEY_FILE}')
    code, _ = out('ip', 'link', 'show', IFACE)
    say(code == 0, f'Interface {IFACE} exists', 'systemctl restart ngao-agent, then journalctl -u ngao-agent -n 30')
    state = load_state()
    if code == 0:
        code, port = out('wg', 'show', IFACE, 'listen-port')
        expected = str(state['port']) if state else None
        say(code == 0 and port.strip() != '0' and (expected is None or port.strip() == expected),
            f'WireGuard listens on UDP {port.strip() or "?"}', 'systemctl restart ngao-agent')
        _, peers = out('wg', 'show', IFACE, 'peers')
        print(f'info  {len(peers.split())} peers on {IFACE}')
    for name, path in (('IPv4', '/proc/sys/net/ipv4/ip_forward'),):
        with open(path) as f:
            say(f.read().strip() == '1', f'{name} forwarding is on', 'sysctl -w net.ipv4.ip_forward=1 (install.sh sets it for good)')
    code, nat = out('nft', 'list', 'table', 'inet', 'ngao')
    say(code == 0 and 'masquerade' in nat, 'NAT and isolation rules are loaded (nft table inet ngao)',
        'systemctl restart ngao-agent')
    if code == 0:
        say('tcp dport 25 drop' in nat, 'Outgoing mail (port 25) is blocked', 'systemctl restart ngao-agent')
        say('oifname "ngao0" drop' in nat, 'People on the VPN are kept apart', 'systemctl restart ngao-agent')
    if ufw_active():
        _, rules = out('ufw', 'status')
        port = str(state['port']) if state else '51820'
        say(f'{port}/udp' in rules and 'ALLOW FWD' in rules, 'UFW lets WireGuard in and forwards it',
            'systemctl restart ngao-agent (it adds the UFW rules)')
    code, enabled = out('systemctl', 'is-enabled', 'nftables')
    say(enabled.strip() != 'enabled', 'nftables.service is not enabled',
        'Its /etc/nftables.conf usually starts with "flush ruleset", which wipes these rules and UFW on boot: '
        'systemctl disable nftables, unless you keep that file yourself.')
    code, _ = out('systemctl', 'is-enabled', 'ngao-agent')
    say(code == 0, 'The agent starts on boot', 'systemctl enable ngao-agent')
    say(state is not None, 'A copy of the last peer list is kept for restarts', 'It appears after the first sync.')
    # The panel, and the clock against the panel's.
    try:
        request = urllib.request.Request(f'{URL}/health/')
        with urllib.request.urlopen(request, timeout=10) as response:
            panel_time = response.headers.get('Date')
        say(True, f'The panel answers at {URL}')
        if panel_time:
            from email.utils import parsedate_to_datetime
            skew = abs(time.time() - parsedate_to_datetime(panel_time).timestamp())
            say(skew < 60, f'Clock is within a minute of the panel ({round(skew)} s)',
                'timedatectl set-ntp true, then check: timedatectl')
    except (OSError, ValueError) as e:
        say(False, f'The panel answers at {URL or "?"} ({type(e).__name__})',
            'Check the address, DNS and https on the panel, and that this server can reach it.')
    if URL and TOKEN:
        try:
            public = run('wg', 'pubkey', stdin=private_key()).strip()
            sync({'public_key': public, 'cpu': cpu(), 'digest': state['digest'] if state else ''})
            say(True, 'The panel accepts this server\'s token')
        except urllib.error.HTTPError as e:
            say(False, f'The panel accepts this server\'s token (HTTP {e.code})',
                'In the panel, open this server and make a new install command, then run it here.')
        except (OSError, RuntimeError) as e:
            say(False, f'The panel accepts this server\'s token ({type(e).__name__})', 'See the panel check above.')
    print('All good.' if not problems else f'{problems} problem{"s" if problems > 1 else ""}.')
    return 1 if problems else 0


if __name__ == '__main__':
    if sys.argv[1:] == ['--check']:
        sys.exit(check())
    main()
