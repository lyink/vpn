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
  and says why. Its own calls go around the tunnel (below), so the check gets
  through even when the tunnel is stalled.
- **Any 401:** disconnects, forgets the token, and opens sign-in with a message.

## How the tunnel works on Android

`android/app/src/main/kotlin/tz/co/ngaovpn/ngao_vpn/`:

| File | What it does |
| --- | --- |
| `TunnelController.kt` | Owns the one tunnel, kept by the process, not the screen. Every connect and disconnect runs on one thread in the order asked, so fast taps end in the state chosen last. Watches for stalls (bytes out, none back for 20 s) and opens the tunnel again, waiting 5 s, 10 s, 20 s … up to 5 min between tries. A new network makes it try at once. Opening it again looks the server's address up again. |
| `TunnelService.kt` | Foreground service of type `systemExempted` (Android's type for VPN apps), with the ongoing notification: server, status and Disconnect, in English or Kiswahili. Keeps the VPN running with the screen off or the app swiped away. |
| `ConfigStore.kt` | The last configuration, encrypted with an AES key in the Android Keystore, in `noBackupFilesDir`. Always-on VPN uses it to connect after a restart without the app. |
| `NgaoApplication.kt` | Answers Android's always-on start (`GoBackend.setAlwaysOnCallback`). |
| `MainActivity.kt` | The method channel for `lib/vpn/vpn_engine.dart`. |

The app's Dart side reads the tunnel's state on opening (`status`), so a tunnel
started earlier, or by always-on, shows as Connected with its server, start time
and data. After 3 failed tries, and only with Automatic server on, it moves to
the fastest other allowed server it hasn't tried. Moving needs a new
configuration from the API, so it happens only while the app is running.

**This app is outside its own tunnel** (`ExcludedApplications`). API calls and
response-time checks then measure the real path and still work when the tunnel
stalls. They go to the same server as the tunnel, so nothing new is revealed.
Tested on a Pixel 7 (Android 17): it also works in lockdown ("Block connections
without VPN"), because Android exempts the VPN app itself. The other options
were protecting each socket (Dart's HTTP client can't) or keeping everything in
the tunnel (wrong response times, and no API while stalled).

**Defaults from the WireGuard library:** MTU 1280. On Airtel LTE, 1280-byte
packets passed the tunnel unfragmented, and the server clamps TCP MSS, so it is
left at that. With the default route as the only route, IPv4 and IPv6 both go
into the tunnel; a server without IPv6 drops it, so it doesn't leak.

Logs (`adb logcat -s NgaoTunnel`) hold states and reasons only, never a key,
a token or a configuration.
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
| VPN on iOS | Not started. See "What iOS would need" below. The rest of the app works there. |
| Public Wi-Fi and start-up connection | Android background work. Both are greyed out in Settings. |
| Backend messages in Kiswahili | The backend's error texts are English only, so a refusal shows in English. |
| Kill switch | Android provides it. The row opens the system's VPN settings. |
| material_ui | Flutter 3.47 deprecated `package:flutter/material.dart` for the `material_ui` package. It still works; `analysis_options.yaml` hides that notice until the move. |

Before Google Play: use an organization account, fill in the VpnService
declaration, and check TCRA's rules on VPNs.

## Firebase (crash reports and push)

Android live builds start Firebase; the demo and iOS don't. The Firebase app is
**vpn** (`tz.co.ngaovpn.ngao_vpn`) in project `mpenzi-86eaa`. Its config files
hold API keys for every app in that project, so Git ignores them. After a fresh
clone, make them again:

```
dart pub global activate flutterfire_cli
dart pub global run flutterfire_cli:flutterfire configure --project=mpenzi-86eaa --platforms=android --android-package-name=tz.co.ngaovpn.ngao_vpn --yes
```

- **Crash reports** (Crashlytics) go from release builds only, with no user id.
- **Push:** after sign-in the app sends its push token and language to
  `PUT /v1/push/`. Signing out removes it. The backend sends with the service
  account in `FIREBASE_CREDENTIALS` (see the backend README).

## Release

A release build stops unless it has an https `API_BASE_URL` and the upload key,
so a demo app can't be published by mistake. Debug builds can still be the demo.

1. Make the upload keystore once, outside this folder, and choose its password yourself
   (keytool is in Android Studio's `jbr\bin`):
   ```
   keytool -genkeypair -v -keystore C:\Users\you\keys\ngaovpn-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
   ```
2. Create `android/key.properties`. Git ignores it, and `*.jks`:
   ```
   storeFile=C:/Users/you/keys/ngaovpn-upload.jks
   storePassword=...
   keyAlias=upload
   keyPassword=...
   ```
3. Build:
   ```
   flutter build appbundle --release --dart-define=API_BASE_URL=https://vpn.thevisiontrader.com/v1
   ```
4. **Back up the keystore and its passwords** somewhere safe and separate (a
   password manager and an offline copy). With Play App Signing, a lost upload
   key can be reset through Google, but it takes days.

In a release build the demo code is left out: a search of the compiled code
found no demo servers, demo plans or "Demo data" labels. "Asha Mushi" and
"asha@example.com" remain only as hints in the sign-up form.

## Test on a real phone

With USB debugging on and the app built against your backend (see above):

```
adb devices                                   # the phone's id
adb logcat -s NgaoTunnel                      # the tunnel's states, live
adb shell dumpsys connectivity | grep "VPN:tz.co.ngaovpn"   # VPN up, its DNS, MTU and which apps it covers
adb shell ping -c 3 9.9.9.9                   # traffic through the tunnel (adb's shell is covered)
adb shell cmd connectivity airplane-mode enable    # and disable
adb shell svc wifi enable                     # and disable
```

On the server: `sudo ngao-check`, and `sudo wg show ngao0 latest-handshakes`.
If the computer uses the phone's hotspot, network tests also cut the computer off.

| Check | How | Expect |
| --- | --- | --- |
| Public IP | Open ipinfo.io in the phone's browser, connected | The server's address |
| DNS leak | dnsleaktest.com, extended test | Only the resolvers in the tunnel (1.1.1.1, 9.9.9.9, or your custom DNS) |
| IPv6 leak | test-ipv6.com | No IPv6 address, or the server's if it has IPv6 |
| Wi-Fi to mobile data and back | Turn Wi-Fi off and on while browsing | Stays Connected, or Reconnecting for a few seconds, with no tap |
| Airplane mode | On for 20 s, then off | Back to Connected with no tap |
| Screen off for an hour | Lock the phone, unplugged | Still connected; the notification shows the time |
| App swiped away | Recents, swipe it away | VPN and notification stay; reopening shows Connected |
| Phone restart | With Always-on VPN on | Connects before the app is opened |
| Lockdown | "Block connections without VPN" on, then Disconnect | No app has internet until you connect again |
| Another VPN app | Connect another VPN | NgaoVPN shows Disconnected and says why |
| Server restart | `sudo reboot` on the server | The phone shows Reconnecting, then Connected, with no tap |
| Split tunneling | Set an app to Direct, reconnect | That app's UID is missing from the VPN's `Uids` in dumpsys |
| Large pages | Open a big site on mobile data | Loads without stalling |

## What iOS would need

Not started. It would need:

- A Network Extension target (`NEPacketTunnelProvider`) running WireGuardKit
  (wireguard-apple), and the app and extension sharing an App Group for the
  configuration and status.
- Apple's Network Extension entitlement (packet tunnel provider) on the App ID,
  with a paid developer account, and VPN use declared in App Store review.
- `NETunnelProviderManager` in the app to install, start and stop the profile,
  and On Demand rules for always-on. iOS shows its own VPN status, so there is
  no notification to build.
- The configuration in the shared Keychain, not in the app's files.
- The method channel in `lib/vpn/vpn_engine.dart` answered from Swift.
