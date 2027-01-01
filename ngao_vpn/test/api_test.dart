import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ngao_vpn/data/models.dart';
import 'package:ngao_vpn/data/repository.dart';
import 'package:ngao_vpn/data/secrets.dart';

import 'support.dart';

/// Every call the app makes, against answers captured from the real backend.
void main() {
  late Backend backend;
  late MemorySecrets secrets;
  late ApiRepository api;
  var ended = 0;

  setUp(() async {
    backend = Backend();
    secrets = MemorySecrets();
    await secrets.write(Secrets.token, 'test-token');
    ended = 0;
    api = ApiRepository('https://api.test/v1', secrets,
        client: backend.client, probe: (s) async => s.probeHost == null ? null : 30, onSessionEnded: () => ended++);
  });

  Future<ApiException> refusal(Future<Object?> call) async {
    try {
      await call;
    } on ApiException catch (e) {
      return e;
    }
    fail('Expected an ApiException');
  }

  test('only https is accepted', () {
    expect(() => ApiRepository('http://api.test/v1', secrets), throwsArgumentError);
  });

  test('guest sign-in stores the token and reads an account with no contact', () async {
    await secrets.delete(Secrets.token);
    backend.routes['POST /auth/guest/'] = answer('guest');
    final account = await api.guest();
    expect(account.name, '');
    expect(account.contact, '');
    expect(account.premium, isFalse);
    expect(await secrets.read(Secrets.token), 'REDACTED');
    expect(backend.auth.single, isNull, reason: 'No token is sent before signing in');
  });

  test('Google sign-in sends the ID token and stores the session', () async {
    await secrets.delete(Secrets.token);
    String? sent;
    backend.routes['POST /auth/google/'] = (r) {
      sent = (jsonDecode(r.body) as Map<String, dynamic>)['id_token'] as String;
      return json(200, {
        'token': 'google-session',
        'account': {'name': 'Asha Mushi', 'email': 'asha@example.com', 'phone': null, 'premium': false, 'premium_expires': null},
      });
    };
    final account = await api.loginGoogle('a-google-id-token');
    expect(sent, 'a-google-id-token');
    expect((account.name, account.contact), ('Asha Mushi', 'asha@example.com'));
    expect(await secrets.read(Secrets.token), 'google-session');
    expect(backend.auth.single, isNull, reason: 'No token is sent before signing in');

    backend.routes['POST /auth/google/'] = (_) => json(503, {'detail': 'Google sign-in isn’t available yet.'});
    final e = await refusal(api.loginGoogle('x'));
    expect(e.status, 503);
    expect(ended, 0, reason: 'A refused sign-in is not an ended session');
  });

  test('me: free and Premium accounts', () async {
    final free = await api.me();
    expect((free.name, free.contact, free.premium, free.expires), ('Fixture Free', '+255700000001', false, null));
    expect(backend.auth.single, 'Token test-token');
    backend.routes['GET /me/'] = answer('me_premium');
    final premium = await api.me();
    expect(premium.premium, isTrue);
    expect(premium.expires, isNotNull);
  });

  test('servers', () async {
    final list = await api.servers();
    expect(list, isNotEmpty);
    final ke = list.firstWhere((s) => s.id == 'ke-1');
    expect((ke.nameEn, ke.city, ke.flag, ke.recommended), ('Kenya', 'Nairobi', 'ke', true));
    expect(ke.probeHost, isNull, reason: 'Example servers offer no probe, so nothing is timed');
    expect(ke.ms, isNull);
    expect(list.firstWhere((s) => s.id == 'fx-1').ms, 30, reason: 'A server with a probe address is timed');
    expect(list.any((s) => s.premium), isTrue);
  });

  test('config: a tunnel that makes a valid WireGuard file', () async {
    backend.routes['POST /servers/*/config/'] = answer('config_ok');
    final config = await api.tunnelConfig('fx-1', 'cHVibGlj');
    expect(config.endpoint, 'fx1.example.com:51820');
    expect(config.addresses, ['10.8.0.2/32']);
    expect(config.dns, ['1.1.1.1', '9.9.9.9']);
    expect(config.keepalive, 25);
    expect(looksLikeWireGuard(config.toWgQuick(privateKey: 'cHJpdmF0ZQ==')), isTrue);
  });

  test('config: each refusal keeps its status and the backend’s words', () async {
    for (final (name, status, words) in [
      ('config_premium', 403, 'This server is for Premium.'),
      ('config_limit', 403, 'You’ve used today’s free data'),
      ('config_busy', 503, 'isn’t available right now'),
      ('config_gone', 404, 'no longer offered'),
      ('config_bad_key', 400, 'Reinstall the app'),
    ]) {
      backend.routes['POST /servers/*/config/'] = answer(name);
      final e = await refusal(api.tunnelConfig('x', 'cHVibGlj'));
      expect(e.status, status, reason: name);
      expect(e.message, contains(words), reason: name);
    }
    expect(ended, 0);
  });

  test('plans', () async {
    final plans = await api.plans();
    expect([for (final p in plans) p.code], ['day', 'week', 'month', 'year']);
    final month = plans[2];
    expect((month.nameEn, month.nameSw, month.price, month.days, month.renews, month.currency),
        ('1 month', 'Mwezi 1', 8000, 30, true, 'TZS'));
    expect(plans.first.renews, isFalse);
  });

  test('usage: a limit, no limit, and a limit used up', () async {
    final free = await api.usage();
    expect((free.today, free.dailyLimit, free.reached), (123456789, 500000000, false));
    backend.routes['GET /usage/'] = answer('usage_premium');
    final premium = await api.usage();
    expect((premium.dailyLimit, premium.reached, premium.share), (null, false, 0.0));
    backend.routes['GET /usage/'] = answer('usage_over');
    expect((await api.usage()).reached, isTrue);
  });

  test('devices, and removing one', () async {
    final list = await api.devices();
    expect(list, hasLength(2));
    expect(list.where((d) => d.thisPhone), hasLength(1));
    final other = list.firstWhere((d) => !d.thisPhone);
    backend.routes['DELETE /devices/${other.id}/'] = answer('device_delete');
    await api.removeDevice(other.id);
    backend.routes['DELETE /devices/999999/'] = answer('device_missing');
    expect((await refusal(api.removeDevice(999999))).status, 404);
  });

  test('payments: paid, refunded and none', () async {
    final list = await api.payments();
    expect(list, hasLength(2));
    expect(list.first.refunded, isTrue);
    expect((list.last.planEn, list.last.planSw, list.last.amount, list.last.refunded), ('1 month', 'Mwezi 1', 8000, false));
    backend.routes['GET /payments/'] = answer('payments_empty');
    expect(await api.payments(), isEmpty);
  });

  test('pages: headings and paragraphs, and 404 when not published', () async {
    final page = await api.page('privacy');
    expect(page.title(false), 'Privacy policy');
    expect(page.title(true), 'Sera ya faragha');
    // The backend sends the English text when there is no Kiswahili.
    expect(page.body(true), page.bodyEn);
    final blocks = pageBlocks(page.body(false));
    expect(blocks.where((b) => b.heading).map((b) => b.text), ['What we keep', 'What we don\'t keep', 'Others involved', 'Your choices']);
    expect(blocks.first, (heading: false, text: '[Draft. Have a lawyer check this before you publish it.]'));
    backend.routes['GET /pages/privacy/'] = answer('page_unpublished');
    expect((await refusal(api.page('privacy'))).status, 404);
  });

  test('a 401 ends the session; a refusal before signing in does not', () async {
    backend.routes['GET /me/'] = answer('unauthorized');
    final e = await refusal(api.me());
    expect((e.status, e.message), (401, 'Please sign in again.'));
    expect(ended, 1);

    backend.routes['POST /auth/login/'] = (_) => json(401, {'detail': 'x'});
    await refusal(api.loginEmail('a@b.co', 'x'));
    expect(ended, 1, reason: 'A refused sign-in is not an ended session');

    // A saved account whose token went missing must still end up at sign-in.
    await secrets.delete(Secrets.token);
    await refusal(api.me());
    expect(ended, 2);
    expect(backend.auth.last, isNull);
  });

  test('offline is told apart from a refusal', () async {
    backend.routes['GET /usage/'] = noNetwork;
    try {
      await api.usage();
      fail('Expected no network');
    } catch (e) {
      expect(isOffline(e), isTrue);
    }
    expect(isOffline(const ApiException(500, null)), isFalse);
  });

  test('page text splits into headings and paragraphs', () {
    expect(pageBlocks('# One\nline a\nline b\n\npara 2\n## Two\n\n#\n'), [
      (heading: true, text: 'One'),
      (heading: false, text: 'line a\nline b'),
      (heading: false, text: 'para 2'),
      (heading: true, text: 'Two'),
    ]);
  });
}
