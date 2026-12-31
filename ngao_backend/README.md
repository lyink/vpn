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
