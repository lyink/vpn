# NgaoVPN runbook

For whoever runs the live service. Commands run as root on the machine named.
Never paste tokens, keys or passwords into chats or tickets.

## The live setup

| Part | Where |
| --- | --- |
| API and panel | https://vpn.thevisiontrader.com on 23.238.90.61 (shared with Vision Trader and Dini: never touch `/srv/visiontrader`, `/srv/dini` or their services) |
| Code | `/srv/ngaovpn/app`, venv `/srv/ngaovpn/venv`, settings `/srv/ngaovpn/.env` (600, user `ngaovpn`) |
| Services | `ngaovpn` (gunicorn on 127.0.0.1:8020), `ngao-agent` (WireGuard), timers `ngaovpn-cleanup` (03:15 UTC) and `ngaovpn-backup` (02:30 UTC) |
| Database | PostgreSQL `ngaovpn_live`, role `ngaovpn_live` |
| Web | nginx site `ngaovpn`, certificate `vpn.thevisiontrader.com` (certbot renews it) |
| Backups | `/var/backups/ngaovpn` and `ngaobackup@107.175.95.5`, 14 each, encrypted with age. The only key that opens them is `C:\Users\lyinkjr\tools\age\ngao-backup-key.txt` on the owner's PC. |
| SSH | Keys only. Log in with `ssh -i ~/.ssh/vt_vps root@23.238.90.61` or as `ops`. |

Health at a glance: `curl https://vpn.thevisiontrader.com/health/` and, on each
VPN machine, `sudo ngao-check`.

## Add a VPN server

1. A Debian 12 or Ubuntu 22.04+ machine with a public IPv4. Make a DNS name
   for it (such as `ke1.example.com`) pointing straight at it. No web proxy:
   Cloudflare's orange cloud doesn't carry WireGuard.
2. Panel: Servers, Add server. Give an IPv6 network only if the machine has
   working IPv6. Set "Most people at once" (below).
3. Open the UDP and TCP ports the panel shows in the hosting company's
   firewall. The agent opens UFW on the machine itself.
4. On the machine, run the one-time install command from the panel. It holds
   the server's token, so only the owner runs it.
5. Check: `sudo ngao-check` says "All good", the panel shows Online, and a
   phone connects and browses. Then `sudo reboot` and check again.

**Most people at once:** WireGuard itself is light. The limit is bandwidth.
Take the machine's sustained bandwidth in Mbit/s, keep 30% spare, and divide
by about 2 Mbit/s per active person (browsing and social media; video needs
more): a 1 Gbit/s machine gives about 350. CPU is rarely the limit below
1 Gbit/s; 1 GB of memory is plenty. Lower it if `ngao-check` or the panel shows
high CPU at busy hours.

## Replace a server

Add the new one first (above), check it, then remove the old one. Phones on
Automatic server move by themselves after a few failed tries; others are asked
to pick another server.

## Remove a server

1. Panel: open the server and turn off "Offer it in the app". Wait a day for
   people to move.
2. Delete it in the panel. Its token stops working at once.
3. On the machine, remove the NgaoVPN parts (commands at the end of
   `ngao_backend/README.md`, "To remove a server's NgaoVPN parts"), or delete
   the machine.

## Update the backend

On this PC, in the repo: run `python manage.py test` and `flutter test` first. Then:

```
git archive --format=tar.gz -o backend.tgz HEAD:ngao_backend
scp -i ~/.ssh/vt_vps backend.tgz root@23.238.90.61:/tmp/
```
On 23.238.90.61:
```
/usr/local/bin/ngaovpn-backup                       # a fresh backup first
tar -xzf /tmp/ngaovpn-backend.tgz -C /srv/ngaovpn/app && chown -R ngaovpn:ngaovpn /srv/ngaovpn/app
cd /srv/ngaovpn/app
M="sudo -u ngaovpn /srv/ngaovpn/venv/bin/python manage.py"
sudo -u ngaovpn /srv/ngaovpn/venv/bin/pip install -r requirements.txt
$M migrate && $M collectstatic --noinput && $M check --deploy
systemctl restart ngaovpn && curl -s https://vpn.thevisiontrader.com/health/
```
Don't use `set -o pipefail` with `grep` in one-off scripts: an empty grep stops
the script before migrate.

## Update the agent on a VPN machine

The agent comes from the backend, so update the backend first. Then on each
VPN machine, re-run the install command (the token stays in `/etc/ngao/agent.env`):

```
TOKEN=$(grep '^NGAO_TOKEN=' /etc/ngao/agent.env | cut -d= -f2-)
curl -fsSL https://vpn.thevisiontrader.com/agent/install.sh | NGAO_TOKEN="$TOKEN" bash
unset TOKEN
```
Restarting the agent doesn't disconnect anyone. It ends with `ngao-check`.

## Restore a backup

1. Pick one: `ls /var/backups/ngaovpn` (or on 107.175.95.5, `~ngaobackup/`).
2. Copy it to the owner's PC and decrypt it there, streaming into a scratch
   database on the server, so no unencrypted copy is saved:
   ```
   scp -i ~/.ssh/vt_vps root@23.238.90.61:/var/backups/ngaovpn/<file>.dump.age .
   ssh -i ~/.ssh/vt_vps root@23.238.90.61 "sudo -u postgres createdb -O ngaovpn_live ngaovpn_restore"
   age -d -i C:\Users\lyinkjr\tools\age\ngao-backup-key.txt <file>.dump.age | ssh -i ~/.ssh/vt_vps root@23.238.90.61 "sudo -u postgres pg_restore --no-owner --role=ngaovpn_live -d ngaovpn_restore"
   ```
3. Check it (counts of users, servers, payments). To switch to it:
   `systemctl stop ngaovpn`, rename the databases
   (`ALTER DATABASE ngaovpn_live RENAME TO ngaovpn_broken; ALTER DATABASE ngaovpn_restore RENAME TO ngaovpn_live;`),
   `systemctl start ngaovpn`. Keep the broken one until you're sure.

Tested on 2026-12-31: a backup restored into a scratch database with the same
19 tables and row counts.

## If a machine is hacked

Act in this order. Speed matters more than tidiness.

1. **Cut it off.** At the hosting company, disconnect or firewall the machine
   (don't delete it yet; its disk is evidence).
2. **A VPN machine:** in the panel, turn the server off and delete it, so its
   token stops working. People move to other servers. Build a new machine and
   add it as a new server. Nothing on a VPN machine can sign in to the panel.
3. **The backend machine (23.238.90.61):**
   - Change the panel passwords of every staff account, and remove staff who
     shouldn't be there.
   - Make a new `SECRET_KEY` in `.env`: this signs everyone out of the panel.
   - Sign every app user out: `$M shell -c "from accounts.models import AppToken; AppToken.objects.all().delete()"`.
   - Make new tokens for every VPN server (panel: each server, new install
     command) and re-run install on each machine.
   - Change the database password in `.env` and PostgreSQL.
   - Replace the SSH keys that could log in (`vt_vps`, `ngao_backup`) and
     remove the old ones from `authorized_keys` here and on 107.175.95.5.
   - If the attacker could have been root for long, build a clean machine
     and restore the last backup from before the break-in (above).
4. **Tell people** if personal data could have been read: phone numbers,
   names, emails, payments. No sites visited are stored, and no addresses
   people connect from.
5. **Afterwards:** check what let them in (outdated packages, a leaked key, a
   weak password) and fix that before going live again.
