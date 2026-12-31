# What the app expects from the backend

The Django project in `ngao_backend` is the source of truth. This page describes
what the app sends and reads. `test/fixtures` holds real answers captured from it.

Base address: `API_BASE_URL`, https only, such as `https://api.example.com/v1`.
All bodies are JSON. Signed-in calls send `Authorization: Token <token>`.
Errors use an HTTP error status and `{"detail": "Text shown to the person"}`.
The text is in English only for now.

| Call | Sign-in | Body | Answer |
| --- | --- | --- | --- |
| `POST /auth/otp/` | No | `phone`, and for a new account `name`, `email` | Empty |
| `POST /auth/otp/verify/` | No | `phone`, `code` | Session |
| `POST /auth/login/` | No | `email`, `password` | Session |
| `POST /auth/password-reset/` | No | `email` | Empty, whether or not the account exists |
| `POST /auth/guest/` | No | `{}` | Session, with an empty `name` and no email or phone |
| `POST /auth/logout/` | Yes | `{}` | Empty. Also removes this phone's device. |
| `GET /me/` | Yes | | Account |
| `DELETE /me/` | Yes | | Empty. 403 for staff. |
| `GET /servers/` | Yes | | List of servers |
| `POST /servers/{id}/config/` | Yes | `public_key` | Tunnel |
| `GET /usage/` | Yes | | Usage |
| `GET /devices/` | Yes | | List of devices |
| `DELETE /devices/{id}/` | Yes | | Empty. That phone is signed out and loses its VPN access. |
| `GET /payments/` | Yes | | List of payments, newest first, at most 100 |
| `GET /plans/` | No | | List of plans on sale |
| `GET /pages/{slug}/` | No | | Page. 404 until staff publish it. |

**Session:** `{"token": "...", "account": Account}`

**Account.** `email` or `phone` may be null. `premium_expires` is null without Premium.

```json
{"name": "Asha Mushi", "email": "asha@example.com", "phone": "+255712345678",
 "premium": true, "premium_expires": "2027-01-30T00:00:00+00:00"}
```

**Server.** `probe_host` is any address on that server which accepts TCP. The
app times a connection to it, because WireGuard itself doesn't answer strangers.
It is null for example servers.

```json
{"id": "ke-1", "country_en": "Kenya", "country_sw": "Kenya", "country_code": "KE",
 "city": "Nairobi", "longitude": 36.8, "latitude": -1.3, "load": 38,
 "premium": false, "recommended": true, "probe_host": "ke1.example.com", "probe_port": 8443}
```

**Tunnel.** The backend registers `public_key` as a peer on the server first, then answers:

```json
{"addresses": ["10.8.0.14/32"], "dns": ["1.1.1.1", "9.9.9.9"],
 "server_public_key": "base64", "preshared_key": "base64",
 "endpoint": "ke1.example.com:51820",
 "allowed_ips": ["0.0.0.0/0", "::/0"], "keepalive": 25}
```

Refusals, each with its own `detail`:

| Status | Why | What the app does |
| --- | --- | --- |
| 400 | The phone's key is unusable | Shows the text |
| 403 | Premium server on a free account, today's free data used up, or too many devices | Shows the text. Asks `/me/` and `/usage/`, and offers Upgrade when Premium or the daily limit is the cause. |
| 404 | The server is no longer offered | Shows the text and reloads the server list |
| 503 | The server is down or full | Shows the text |

**Usage.** Bytes counted by the servers today, a day in Tanzanian time (Africa/Dar_es_Salaam).
`daily_limit` is null for Premium or when staff set no limit.

```json
{"today": 123456789, "daily_limit": 500000000}
```

**Device.** `this_phone` is true for the phone making the call. A phone appears
after its first successful `/config/`.

```json
{"id": 221, "this_phone": true, "added": "2026-12-31T06:43:56+00:00", "last_used": "2026-12-31T06:43:56+00:00"}
```

**Payment.** `status` is `paid` or `refunded`.

```json
{"id": 67, "plan_en": "1 month", "plan_sw": "Mwezi 1", "amount": 8000, "currency": "TZS",
 "status": "paid", "created": "2026-12-31T06:43:56+00:00"}
```

**Plan.** In the order staff set. `days` is how long Premium lasts.

```json
{"code": "month", "name_en": "1 month", "name_sw": "Mwezi 1", "price": 8000,
 "currency": "TZS", "days": 30, "renews": true}
```

**Page.** `body_sw` falls back to the English. In the body, a line starting with
`#` is a heading, and an empty line separates paragraphs.

```json
{"title_en": "Privacy policy", "title_sw": "Sera ya faragha", "body_en": "# What we keep\n...", "body_sw": "..."}
```

## How the app uses these

- **Any 401** on a signed-in call ends the session: the app disconnects, deletes
  the token and opens sign-in with a short message.
- **Back on screen**, the app asks `/me/`, `/usage/` and `/servers/` again, at most once a minute.
- **While connected**, it asks `/usage/` at most once a minute, and disconnects with
  a reason once today's free data is used up, because the server is about to drop the phone.
- **When the link stalls** (bytes go out, none come back for 20 seconds) it asks
  `/me/` and `/usage/`. If Premium ended on a Premium server, or the daily limit
  is reached, it disconnects and says why. If the tunnel swallows those calls,
  after 60 seconds of silence it closes the tunnel, asks over the normal network,
  and then either says why access ended, connects again, or shows that the phone is offline.

## The server must check these itself

- Premium: refuse `/config/` for a premium server on a free account. The lock in
  the app is only a picture.
- Data limits, devices per account, and removing old peers.
- Sign-in codes: expiry, few attempts, and a limit per phone and per address.
- Store purchases: check receipts with Google and Apple before setting `premium`.

The phone's WireGuard private key never leaves the phone. Don't ask for it.
