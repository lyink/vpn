# NgaoVPN backend

The Django project behind the NgaoVPN app: the app's API, a management panel for
staff, and an agent that keeps each WireGuard server up to date.

## Try it on your computer

Python 3.10 or newer.

```
python -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
pip install -r requirements.txt
echo DEBUG=1 > .env
python manage.py migrate
python manage.py createsuperuser   # Your email and password. This makes you an owner.
python manage.py seed_demo         # Optional: made-up servers, people and payments
python manage.py runserver
```

Open http://localhost:8000/panel/. Sign-in codes are printed in the terminal.
Example servers can't be connected to. Run the tests with `python manage.py test`.

To save this backend's answers as test files for the app, with `runserver` running:

```
python manage.py capture_fixtures ../ngao_vpn/test/fixtures
```

It works only with `DEBUG=1`. It makes three test people with phones +255700000001 to 3
and replaces tokens and keys with REDACTED.

## Put it online

1. Get a machine with a domain name, PostgreSQL and Python.
2. Copy `.env.example` to `.env` and fill it in. Remove any `DEBUG=1`.
3. Run:
   ```
   pip install -r requirements.txt
   python manage.py migrate
   python manage.py createcachetable
   python manage.py collectstatic --noinput
   python manage.py createsuperuser
   python manage.py check --deploy
   gunicorn config.wsgi --workers 3 --bind 127.0.0.1:8000
   ```
   Keep gunicorn running with systemd or your host's process manager.
4. Put Caddy or nginx in front for https. With Caddy the whole file is:
   ```
   api.example.com {
       reverse_proxy 127.0.0.1:8000
   }
   ```
   With nginx, pass `Host`, and **set** (don't append to) `X-Forwarded-For` and
   `X-Forwarded-Proto` yourself. Keep `PROXY_COUNT=1`.
5. Every day, from cron: `python manage.py cleanup`. Back up the database too.

## Add a VPN server

1. Get a Debian 12 or Ubuntu 22.04+ machine with a public address.
2. In the panel: Servers, Add server.
3. Open the two ports it shows and run the command it gives you on that machine.

The agent asks the panel for changes every 3 seconds, so nothing has to reach
into the server. If the panel is down, connected people stay connected.
It also keeps people on the VPN apart from each other and from private networks,
and blocks outgoing mail on port 25.

- **Check a server:** `sudo ngao-check` reports the interface, port, forwarding,
  NAT, isolation, port 25, UFW, boot start, panel access, token and clock, with
  a fix for each failure. It prints no keys or tokens. install.sh runs it at the end.
- **Restarts:** the agent keeps the panel's last answer in `/etc/ngao/state.json`
  (root only) and brings those peers back on start, before asking the panel.
  Restarting the agent doesn't interrupt anyone (tested: 60 of 60 pings got
  through on a connected phone).
- **UFW:** when UFW is on, the agent opens the WireGuard and response-time ports
  and allows forwarding from `ngao0`. Its own nftables table `inet ngao` still
  does the isolation. Any other firewall must allow the two ports.
- **Machines that run other things:** install.sh installs with `--no-upgrade`
  and changes only: `/etc/sysctl.d/60-ngao.conf` (forwarding), `/etc/ngao/`,
  `/usr/local/lib/ngao_agent.py`, `/usr/local/bin/ngao-check`, the
  `ngao-agent` service, the `inet ngao` nftables table and, with UFW, three
  UFW rules marked NgaoVPN. Don't enable `nftables.service` if its
  `/etc/nftables.conf` starts with `flush ruleset`: on boot it would wipe these
  rules and UFW's.
- **Test without a phone:** `sudo bash tests/netns/run.sh` runs real WireGuard,
  the agent, one server and two clients in network namespaces, and removes it
  all at the end. It changes nothing outside those namespaces.

To remove a server's NgaoVPN parts:

```
sudo systemctl disable --now ngao-agent
sudo ip link del ngao0; sudo nft delete table inet ngao
sudo ufw status numbered        # then: sudo ufw delete <n> for each NgaoVPN rule
sudo rm -rf /etc/ngao /usr/local/lib/ngao_agent.py /usr/local/bin/ngao-check \
    /etc/systemd/system/ngao-agent.service /etc/sysctl.d/60-ngao.conf
sudo sysctl -w net.ipv4.ip_forward=0 net.ipv6.conf.all.forwarding=0   # only if nothing else needs it
```

The test setup on 23.238.90.61 also added: user `ngaovpn`, `/srv/ngaovpn`, the
`ngaovpn` service (gunicorn on 127.0.0.1:8020), PostgreSQL role and database
`ngaovpn`, the nginx site `ngaovpn` and the certificate for
vpn.thevisiontrader.com. Remove them with `systemctl disable --now ngaovpn`,
`rm /etc/nginx/sites-enabled/ngaovpn` and `nginx -t && systemctl reload nginx`,
`sudo -u postgres dropdb ngaovpn; sudo -u postgres dropuser ngaovpn`,
`certbot delete --cert-name vpn.thevisiontrader.com`, `userdel ngaovpn` and
`rm -rf /srv/ngaovpn`.

## Push notifications

1. Firebase console, project mpenzi-86eaa: Project settings, Service accounts,
   Generate new private key. Keep the JSON off chats and out of Git.
2. Copy it to the server, outside the app folder, readable only by the app:
   `install -m 600 -o ngaovpn -g ngaovpn key.json /srv/ngaovpn/firebase-sa.json`
3. Add `FIREBASE_CREDENTIALS=/srv/ngaovpn/firebase-sa.json` to `.env` and restart.
4. Reminders: run `python manage.py send_reminders` hourly or daily (a systemd
   timer like `ngaovpn-cleanup`). It sends "Premium ends tomorrow" once per renewal.

Without `FIREBASE_CREDENTIALS` nothing is sent. Tokens Firebase no longer knows
are forgotten. Tokens and keys are never logged.

## Connect the app

```
flutter run --dart-define=API_BASE_URL=https://api.example.com/v1
```

The app accepts https only, so use your real domain or a tunnel such as
cloudflared or ngrok while developing. The app README has the steps for a phone
and your own computer, including `PUBLIC_URL`, `ALLOWED_HOSTS` and `PROXY_COUNT`.
`docs/API.md` in the app lists every call it makes.

## Who can do what

| Role | Can |
| --- | --- |
| Support | See people, servers, plans and payments. Suspend people and remove devices. |
| Manager | Also change servers, plans and pages, give Premium, record and refund payments, delete accounts, see activity. |
| Owner | Also manage staff and settings. |

## What is stored about people

Name, phone, email, when Premium ends, payments, a public key per phone, the time
each phone last connected to each server, and bytes used per day (deleted after 90 days by `cleanup`).
Not stored: sites visited, or the addresses people connect from. The agent
drops those addresses before it reports. Your web server's own access log does
record addresses unless you turn that off.

## Not done yet

- **Google Play and App Store payments.** The app has no billing yet, so staff
  record payments by hand. Plans that "renew" don't charge anyone until billing exists.
- **Google and Apple sign-in.**
- **Beem SMS** is written but hasn't been tried with a real Beem account.
- **Error texts in Kiswahili.** API errors are English only, and the app shows them as they are.

## Where things are

```
accounts/  people, sign-in codes, app sessions, SMS
vpn/       servers, devices, addresses, data use, and agent/ for the machines
billing/   plans and payments
panel/     the management panel, public pages and settings
config/    settings and addresses
```

The app uses every call in `config/api_urls.py`.
