#!/usr/bin/env bash
# Turns a fresh Debian 12 or Ubuntu 22.04+ machine into an NgaoVPN server.
#   curl -fsSL @@PUBLIC_URL@@/agent/install.sh | sudo NGAO_TOKEN=... bash
# Running it again updates the agent.
set -euo pipefail

URL="@@PUBLIC_URL@@"

[ "$(id -u)" = 0 ] || { echo "Run this with sudo."; exit 1; }
[ -n "${NGAO_TOKEN:-}" ] || { echo "Set NGAO_TOKEN to the token from the panel."; exit 1; }
command -v apt-get >/dev/null || { echo "This script needs Debian or Ubuntu."; exit 1; }

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
# --no-upgrade: on a machine that runs other things, don't touch what is there.
apt-get install -yq --no-upgrade wireguard-tools nftables iproute2 python3 curl

cat >/etc/sysctl.d/60-ngao.conf <<'EOF'
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1
EOF
sysctl -q --system

install -d -m 700 /etc/ngao
curl -fsSL "$URL/agent/ngao_agent.py" -o /usr/local/lib/ngao_agent.py.new
python3 -m py_compile /usr/local/lib/ngao_agent.py.new
mv /usr/local/lib/ngao_agent.py.new /usr/local/lib/ngao_agent.py
( umask 077; printf 'NGAO_URL=%s\nNGAO_TOKEN=%s\n' "$URL" "$NGAO_TOKEN" >/etc/ngao/agent.env )

# "sudo ngao-check" reports what works and how to fix what doesn't. It prints no keys or tokens.
cat >/usr/local/bin/ngao-check <<'EOF'
#!/bin/sh
set -a
. /etc/ngao/agent.env
exec /usr/bin/python3 /usr/local/lib/ngao_agent.py --check
EOF
chmod 755 /usr/local/bin/ngao-check

cat >/etc/systemd/system/ngao-agent.service <<'EOF'
[Unit]
Description=NgaoVPN server agent
After=network-online.target
Wants=network-online.target

[Service]
EnvironmentFile=/etc/ngao/agent.env
ExecStart=/usr/bin/python3 -u /usr/local/lib/ngao_agent.py
Restart=always
RestartSec=3
ProtectHome=true
PrivateTmp=true
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable -q ngao-agent
systemctl restart ngao-agent
sleep 5
systemctl is-active -q ngao-agent || { journalctl -u ngao-agent -n 20 --no-pager; exit 1; }
echo
/usr/local/bin/ngao-check || true
echo
echo "Done. This server should show as online in the panel within a few seconds."
echo "The agent opens UFW itself. Any other firewall, or your host's, must allow the UDP and TCP ports shown in the panel."
