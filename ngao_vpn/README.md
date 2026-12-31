# NgaoVPN

Flutter app for Android and iOS, in English and Kiswahili, with dark and light mode.
The backend is the Django project in `../ngao_backend`.

## Run it

You need Flutter 3.29 or newer. In this folder:

```
dart run tool/setup.dart
flutter run
```

The first command adds the Android and iOS files that match your Flutter version
and links the WireGuard library. After that, use `flutter run` alone.

This starts the **demo**: made-up servers, plans, data use, devices and payments,
and no real VPN. It makes no network calls. Screens with made-up figures say "Demo data".

## Test and build

```
flutter analyze
flutter test
flutter build appbundle --dart-define=API_BASE_URL=https://api.example.com/v1
```

`test/api_test.dart` reads real backend answers saved in `test/fixtures`. To save
them again after the backend changes, start its `runserver`, then in `ngao_backend`:

```
python manage.py capture_fixtures ../ngao_vpn/test/fixtures
```

`test/live_test.dart` runs the app against those answers: the daily limit, Premium
ending while connected, an ended session, refreshing on return, and each screen in both languages.

## Run on a phone against your own computer

The app accepts https only, so the backend goes through a tunnel. On Windows:

1. Terminal 1, start a tunnel and note its https address:
   ```
   ngrok http 8000
   ```
   or `cloudflared tunnel --url http://localhost:8000`. The address looks like
   `https://abcd-12-34.ngrok-free.app` or `https://some-words.trycloudflare.com`.
2. Put that address in `ngao_backend\.env` (replace the example host):
   ```
   DEBUG=1
   PUBLIC_URL=https://abcd-12-34.ngrok-free.app
   ALLOWED_HOSTS=abcd-12-34.ngrok-free.app,localhost,127.0.0.1
   PROXY_COUNT=1
   ```
   `DEBUG=1` allows every host anyway. `ALLOWED_HOSTS` matters once you turn it
   off. `PROXY_COUNT=1` makes sign-in limits count each phone, not the tunnel.
3. Terminal 2, start the backend. It reads `.env` only when it starts:
   ```
   cd ngao_backend
   .venv\Scripts\activate
   python manage.py runserver 127.0.0.1:8000
   ```
   Sign-in codes and password reset emails are printed in this terminal.
4. Plug in the phone with USB debugging on, then:
   ```
   cd ngao_vpn
   flutter devices
   flutter run -d <your phone's id> --dart-define=API_BASE_URL=https://abcd-12-34.ngrok-free.app/v1
   ```
   Note the `/v1` at the end. A free ngrok address changes each time ngrok starts,
   so update `.env` and `API_BASE_URL` together.

The example servers from `seed_demo` can't be connected to: Connect answers
"This server isn't available right now". Anything that opens a tunnel needs a real
WireGuard server, added in the panel under Servers (see the backend README). The
server's agent reaches the panel through `PUBLIC_URL`, so the tunnel address works for that too.

## What the app does with the backend

- **Plans, daily data, devices, payments and text pages** come from the backend.
  Text pages show "isn't ready yet" until staff publish them in the panel.
- **Connect refused:** Home shows the backend's own words, and offers Upgrade when
  Premium or today's free data is the cause.
- **Access ends while connected:** the server drops the phone. The app notices
  when the link stalls or when the daily figure reaches the limit, disconnects
  and says why. If the stalled tunnel swallows the check, after 60 seconds it
  closes the tunnel and asks over the normal network. Your traffic isn't flowing
  through a stalled tunnel anyway, but during that check apps can use the normal
  connection unless Android's "Block connections without VPN" is on.
- **Any 401:** disconnects, forgets the token, and opens sign-in with a message.
- **Back on screen:** the account, today's data and the server list are fetched
  again, at most once a minute.

## Connect for real

- **Your own server, with no backend:** build with any https `API_BASE_URL`, then use
  Settings > Import configuration and paste a WireGuard `.conf`. Signing in still
  needs the backend's guest or sign-in call.
- **Your backend:** see `docs/API.md` and build with its address.

"Connected" appears only once data has come back from the server.

## Not done yet

| Part | What it needs |
| --- | --- |
| Payments | Google Play Billing and StoreKit, plus receipt checks on the server. With a backend, Buy says payments aren't available. Prices come from the backend's plans. |
| Google and Apple sign-in | Their SDKs and your keys. The buttons show in the demo only. |
| VPN on iOS | A Network Extension and Apple's entitlement. The rest of the app works there. |
| Public Wi-Fi and start-up connection | Android background work. Both are greyed out in Settings. |
| Backend messages in Kiswahili | The backend's error texts are English only, so a refusal shows in English. |
| Kill switch | Android provides it. The row opens the system's VPN settings. |
| material_ui | Flutter 3.47 deprecated `package:flutter/material.dart` for the `material_ui` package. It still works; `analysis_options.yaml` hides that notice until the move. |

Before Google Play: use an organization account, fill in the VpnService
declaration, and check TCRA's rules on VPNs.
