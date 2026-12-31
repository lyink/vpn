#!/usr/bin/env bash
# Real WireGuard, the real agent, one server and two phones, all inside network
# namespaces. Needs root, wireguard-tools, nftables, iproute2, python3 and curl.
#
#   sudo bash tests/netns/run.sh
#
# Nothing outside the namespaces it makes is changed: not the host's
# interfaces, firewall, UFW or sysctl. Everything is removed at the end.
#
#   wan     the internet: 203.0.113.10 (web on 80, mail on 25),
#           a private network 192.168.77.1, and the stand-in panel
#   srv     the VPN server running ngao_agent.py, behind 198.51.100.1
#   c1, c2  two phones on the VPN
set -uo pipefail

[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
for tool in wg nft ip python3 curl; do command -v $tool >/dev/null || { echo "Needs $tool"; exit 1; }; done

HERE=$(cd "$(dirname "$0")" && pwd)
AGENT="$HERE/../../vpn/agent/ngao_agent.py"
WORK=$(mktemp -d /tmp/ngao-netns.XXXX)
chmod 700 "$WORK"
P=ngaotest
PASS=0; FAIL=0
pids=()

cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null; done
    # Anything still running inside the namespaces goes too, then the namespaces.
    for ns in wan srv c1 c2; do ip netns pids $P-$ns 2>/dev/null | xargs -r kill 2>/dev/null; done
    sleep 0.5
    for ns in wan srv c1 c2; do
        ip netns pids $P-$ns 2>/dev/null | xargs -r kill -9 2>/dev/null
        ip netns del $P-$ns 2>/dev/null
    done
    rm -rf "$WORK"
}
trap cleanup EXIT

ok() { echo "ok    $1"; PASS=$((PASS + 1)); }
bad() { echo "FAIL  $1"; FAIL=$((FAIL + 1)); }
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
refuse() { local what=$1; shift; if "$@" >/dev/null 2>&1; then bad "$what"; else ok "$what"; fi; }
inns() { local ns=$1; shift; ip netns exec $P-$ns "$@"; }

# --- Network ---
for ns in wan srv c1 c2; do ip netns add $P-$ns; inns $ns ip link set lo up; done
link() {  # link NS1 ADDR1 NS2 ADDR2
    ip link add $P-a type veth peer name $P-b
    ip link set $P-a netns $P-$1; ip link set $P-b netns $P-$3
    inns $1 ip link set $P-a name eth-$3; inns $3 ip link set $P-b name eth-$1
    inns $1 ip addr add $2 dev eth-$3; inns $3 ip addr add $4 dev eth-$1
    inns $1 ip link set eth-$3 up; inns $3 ip link set eth-$1 up
}
link wan 198.51.100.254/24 srv 198.51.100.1/24
link wan 192.0.2.1/30 c1 192.0.2.2/30
link wan 192.0.2.5/30 c2 192.0.2.6/30
inns wan sysctl -qw net.ipv4.ip_forward=1
inns wan ip link add web type dummy; inns wan ip addr add 203.0.113.10/32 dev web; inns wan ip link set web up
inns wan ip link add lan type dummy; inns wan ip addr add 192.168.77.1/32 dev lan; inns wan ip link set lan up
inns srv ip route add default via 198.51.100.254
inns c1 ip route add 198.51.100.0/24 via 192.0.2.1
inns c2 ip route add 198.51.100.0/24 via 192.0.2.5

# --- Things on the internet: they report who connected, as the world sees it ---
cat >"$WORK/listen.py" <<'EOF'
import socket, sys, threading
def serve(host, port):
    s = socket.create_server((host, port))
    while True:
        c, (addr, _) = s.accept()
        c.sendall(f"HTTP/1.0 200 OK\r\n\r\nfrom {addr}\n".encode()); c.close()
for h, p in [('203.0.113.10', 80), ('203.0.113.10', 25), ('192.168.77.1', 80)]:
    threading.Thread(target=serve, args=(h, p), daemon=True).start()
threading.Event().wait()
EOF
# Background programs start with ip netns exec itself, not a function, so $! is the program.
ip netns exec $P-wan python3 "$WORK/listen.py" & pids+=($!)

# --- The panel and the two phones' keys ---
python3 -c "import secrets; print(secrets.token_urlsafe(24))" >"$WORK/token"
echo '[]' >"$WORK/reports.json"
for c in c1 c2; do wg genkey >"$WORK/$c.key"; wg pubkey <"$WORK/$c.key" >"$WORK/$c.pub"; wg genpsk >"$WORK/$c.psk"; done
peers() {  # peers c1 c2 ...
    python3 - "$WORK" "$@" <<'EOF'
import json, sys
work, names = sys.argv[1], sys.argv[2:]
slot = {'c1': 2, 'c2': 3}
peers = [{'public_key': open(f'{work}/{n}.pub').read().strip(), 'preshared_key': open(f'{work}/{n}.psk').read().strip(),
          'allowed_ips': [f'10.99.0.{slot[n]}/32']} for n in names]
open(f'{work}/peers.json', 'w').write(json.dumps(peers))
EOF
}
peers c1 c2
start_panel() { ip netns exec $P-wan python3 "$HERE/panel.py" 198.51.100.254 "$WORK" & PANEL=$!; pids+=($PANEL); }
start_panel
sleep 1

# --- The agent ---
AGENT_ENV=(env NGAO_URL=http://198.51.100.254:8000 "NGAO_TOKEN=$(cat "$WORK/token")" NGAO_NO_UFW=1
           "NGAO_KEY_FILE=$WORK/server.key" "NGAO_STATE_FILE=$WORK/state.json")
agent() { ip netns exec $P-srv "${AGENT_ENV[@]}" python3 -u "$AGENT" "$@"; }
start_agent() {
    ip netns exec $P-srv "${AGENT_ENV[@]}" python3 -u "$AGENT" >>"$WORK/agent.log" 2>&1 &
    AGENT_PID=$!; pids+=($AGENT_PID)
}
stop_agent() { kill $AGENT_PID; wait $AGENT_PID 2>/dev/null; }
inns srv sysctl -qw net.ipv4.ip_forward=1
start_agent
for _ in $(seq 20); do inns srv wg show ngao0 peers 2>/dev/null | grep -q . && break; sleep 0.5; done
check "the agent brought up ngao0 with the panel's two peers" test "$(inns srv wg show ngao0 peers | wc -l)" = 2
SERVER_PUB=$(inns srv wg show ngao0 public-key)

# --- The phones ---
phone() {  # phone c1 2
    inns $1 ip link add wg0 type wireguard
    inns $1 wg set wg0 private-key "$WORK/$1.key" peer "$SERVER_PUB" preshared-key "$WORK/$1.psk" \
        endpoint 198.51.100.1:51999 allowed-ips 0.0.0.0/0 persistent-keepalive 5
    inns $1 ip addr add 10.99.0.$2/32 dev wg0; inns $1 ip link set wg0 up
    for net in 10.99.0.0/24 203.0.113.0/24 192.168.77.0/24; do inns $1 ip route add $net dev wg0; done
}
phone c1 2; phone c2 3
web() { inns $1 curl -s --max-time 4 "http://$2/"; }

check "c1 shakes hands and reaches the server" inns c1 ping -c 2 -W 2 10.99.0.1
check "c2 shakes hands and reaches the server" inns c2 ping -c 2 -W 2 10.99.0.1
seen=$(web c1 203.0.113.10)
[ "$seen" = "from 198.51.100.1" ] && ok "c1 reaches the internet, seen as the server's address (NAT)" \
    || bad "c1 reaches the internet through NAT (got: ${seen:-nothing})"
refuse "c1 can't reach c2" inns c1 ping -c 2 -W 2 10.99.0.3
refuse "c2 can't reach c1" inns c2 ping -c 2 -W 2 10.99.0.2
refuse "c1 can't reach a private network (192.168.77.1)" web c1 192.168.77.1
refuse "c1 can't send mail on port 25" inns c1 curl -s --max-time 4 http://203.0.113.10:25/
check "the probe port answers for response-time checks" inns c1 bash -c 'exec 3<>/dev/tcp/10.99.0.1/18443'

# --- Counters and what the agent reports ---
inns c1 curl -s --max-time 4 http://203.0.113.10/ >/dev/null
sleep 17   # The agent reports traffic every 15 seconds
python3 - "$WORK" "$(cat "$WORK/c1.pub")" <<'EOF' && ok "traffic is counted per phone, with no endpoints in the report" || bad "traffic report"
import json, sys
reports = json.load(open(f'{sys.argv[1]}/reports.json'))
last = {p['public_key']: p for p in reports[-1]}
c1 = last[sys.argv[2]]
assert c1['rx'] > 0 and c1['tx'] > 0 and c1['handshake'] > 0, c1
assert all(set(p) == {'public_key', 'handshake', 'rx', 'tx'} for r in reports for p in r)
assert '192.0.2.' not in json.dumps(reports), 'An endpoint address leaked'
EOF

# --- Removing a peer ---
peers c1
sleep 5
has_peer() { inns srv wg show ngao0 peers | grep -qF "$(cat "$WORK/$1.pub")"; }
refuse "a removed peer is gone from the server" has_peer c2
refuse "a removed phone loses access" inns c2 ping -c 2 -W 2 10.99.0.1
check "the other phone keeps working" inns c1 ping -c 2 -W 2 10.99.0.1

# --- Panel down: phones stay connected, and a restart brings them back ---
kill $PANEL; wait $PANEL 2>/dev/null; sleep 4
check "with the panel down, c1 stays connected" inns c1 ping -c 2 -W 2 10.99.0.1
stop_agent
inns srv ip link del ngao0   # As after a reboot
start_agent
sleep 4
test "$(ip netns pids $P-srv | wc -l)" = 1 && ok "only one agent runs" || bad "more than one agent runs in srv"
diag() {  # What the server looks like, without keys ("wg show" hides preshared keys)
    echo "      --- agent log"; tail -8 "$WORK/agent.log" | sed 's/^/      /'
    echo "      --- srv"; inns srv ip -br addr show ngao0 | sed 's/^/      /'
    inns srv wg show ngao0 | grep -vE "private key|preshared" | sed 's/^/      /'
    echo "      --- c1"; inns c1 wg show wg0 | grep -E "handshake|transfer|endpoint" | sed 's/^/      /'
}
# A rebuilt interface has no sessions: the phone's old keys no longer work, and
# WireGuard starts a fresh handshake after about 15 seconds without a reply.
for _ in $(seq 15); do inns c1 ping -c 1 -W 2 10.99.0.1 >/dev/null 2>&1 && break; done
if inns c1 ping -c 3 -W 2 10.99.0.1 >/dev/null 2>&1; then
    ok "after a restart with the panel still down, the agent restores the peers"
else
    bad "after a restart with the panel still down, the agent restores the peers"; diag
fi
seen=$(web c1 203.0.113.10)
[ "$seen" = "from 198.51.100.1" ] && ok "and the internet works again" || bad "internet after restart (got: ${seen:-nothing})"
grep -q "Restored 1 peers" "$WORK/agent.log" && ok "the agent says it restored from its saved copy" || bad "restore message"
check "the saved copy can only be read by root" test "$(stat -c %a "$WORK/state.json")" = 600

# --- An agent restart doesn't interrupt anyone ---
ip netns exec $P-c1 ping -i 0.2 -c 40 -W 1 10.99.0.1 >"$WORK/ping.txt" 2>&1 & PING=$!
sleep 1; stop_agent; start_agent
wait $PING
lost=$(grep -oE '[0-9]+% packet loss' "$WORK/ping.txt" | grep -oE '^[0-9]+')
[ "${lost:-100}" -le 5 ] && ok "restarting the agent loses no traffic (${lost}% lost)" || bad "agent restart lost ${lost}% of pings"

# --- --check ---
start_panel; sleep 1
agent --check >"$WORK/check.txt" 2>&1
cat "$WORK/check.txt" | sed 's/^/      /'
if grep -qF "$(cat "$WORK/token")" "$WORK/check.txt" || grep -qF "$(cat "$WORK/server.key")" "$WORK/check.txt"; then
    bad "--check prints no keys or tokens"
else
    ok "--check prints no keys or tokens"
fi
grep -q "ok    Interface ngao0 exists" "$WORK/check.txt" && grep -q "NAT and isolation rules are loaded" "$WORK/check.txt" \
    && ok "--check sees the interface and the rules" || bad "--check output"
grep -qE "privatekey|PrivateKey|PresharedKey" "$WORK/agent.log" && bad "the agent log mentions a key" || ok "the agent log holds no keys"

echo
echo "$PASS passed, $FAIL failed."
[ $FAIL = 0 ]
