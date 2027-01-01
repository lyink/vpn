import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'secrets.dart';

class ApiException implements Exception {
  const ApiException(this.status, this.message);
  final int status;
  final String? message;
  @override
  String toString() => 'ApiException($status, $message)';
}

/// True when the request never got an answer: no network, a timeout, or a
/// connection that broke. Anything else is a real answer or a fault.
bool isOffline(Object e) => e is IOException || e is TimeoutException || e is http.ClientException;

/// Everything the app asks of the backend. docs/API.md describes the calls.
abstract class Repository {
  Future<void> requestOtp(String phone, {String? name, String? email});
  Future<Account> verifyOtp(String phone, String code);
  Future<Account> loginEmail(String email, String password);
  Future<void> requestReset(String email);
  Future<Account> guest();
  Future<Account> loginGoogle(String idToken);
  Future<Account> me();
  Future<void> logout();
  Future<void> deleteAccount();
  Future<List<VpnServer>> servers();
  Future<TunnelConfig> tunnelConfig(String serverId, String publicKey);
  Future<List<Plan>> plans();
  Future<DataUsage> usage();
  Future<List<Device>> devices();
  Future<void> removeDevice(int id);
  Future<List<Payment>> payments();

  /// Throws ApiException(404) when the page isn't published.
  Future<InfoPage> page(String slug);

  /// Where this phone gets push notifications, and in which language.
  Future<void> savePushToken(String token, String lang);
  Future<void> deletePushToken();
}

class ApiRepository implements Repository {
  ApiRepository(this.baseUrl, this._secrets,
      {http.Client? client, this.onSessionEnded, Future<int?> Function(VpnServer server)? probe})
      : _client = client ?? http.Client(),
        _probeWith = probe ?? tcpProbe {
    if (!baseUrl.startsWith('https://')) throw ArgumentError('API_BASE_URL must start with https://');
  }

  final String baseUrl;
  final Secrets _secrets;
  final http.Client _client;

  /// Called when a signed-in call gets 401: the token no longer works.
  final void Function()? onSessionEnded;
  final Future<int?> Function(VpnServer server) _probeWith;

  Future<dynamic> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    request.headers['Accept'] = 'application/json';
    final token = await _secrets.read(Secrets.token);
    if (token != null) request.headers['Authorization'] = 'Token $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 15))).timeout(const Duration(seconds: 15));
    dynamic data;
    try {
      data = response.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      data = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return data;
    // Any 401 outside sign-in means this phone has no working session, even
    // when the token went missing, as after a backup restore.
    if (response.statusCode == 401 && !path.startsWith('/auth/')) onSessionEnded?.call();
    throw ApiException(response.statusCode, data is Map ? data['detail']?.toString() : null);
  }

  Future<Account> _signedIn(dynamic data) async {
    final map = data as Map<String, dynamic>;
    await _secrets.write(Secrets.token, map['token'] as String);
    return Account.fromJson(map['account'] as Map<String, dynamic>);
  }

  @override
  Future<void> requestOtp(String phone, {String? name, String? email}) => _send('POST', '/auth/otp/', {
        'phone': phone,
        if (name != null) 'name': name,
        if (email != null) 'email': email,
      });

  @override
  Future<Account> verifyOtp(String phone, String code) async =>
      _signedIn(await _send('POST', '/auth/otp/verify/', {'phone': phone, 'code': code}));

  @override
  Future<Account> loginEmail(String email, String password) async =>
      _signedIn(await _send('POST', '/auth/login/', {'email': email, 'password': password}));

  @override
  Future<void> requestReset(String email) => _send('POST', '/auth/password-reset/', {'email': email});

  @override
  Future<Account> guest() async => _signedIn(await _send('POST', '/auth/guest/', {}));

  @override
  Future<Account> loginGoogle(String idToken) async =>
      _signedIn(await _send('POST', '/auth/google/', {'id_token': idToken}));

  @override
  Future<Account> me() async => Account.fromJson(await _send('GET', '/me/') as Map<String, dynamic>);

  @override
  Future<void> logout() async {
    try {
      await _send('POST', '/auth/logout/', {});
    } finally {
      await _secrets.delete(Secrets.token);
    }
  }

  @override
  Future<void> deleteAccount() async {
    await _send('DELETE', '/me/');
    await _secrets.delete(Secrets.token);
  }

  @override
  Future<List<VpnServer>> servers() async {
    final data = await _send('GET', '/servers/') as List;
    final list = data.map((e) => VpnServer.fromJson(e as Map<String, dynamic>)).toList();
    return Future.wait(list.map((s) async => s.withMs(await _probeWith(s))));
  }

  /// Times a TCP connection to the server's probe address.
  static Future<int?> tcpProbe(VpnServer s) async {
    final host = s.probeHost;
    if (host == null) return null;
    final watch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(host, s.probePort, timeout: const Duration(seconds: 2));
      watch.stop();
      socket.destroy();
      return watch.elapsedMilliseconds;
    } on SocketException {
      return null;
    }
  }

  @override
  Future<TunnelConfig> tunnelConfig(String serverId, String publicKey) async => TunnelConfig.fromJson(
      await _send('POST', '/servers/$serverId/config/', {'public_key': publicKey}) as Map<String, dynamic>);

  List<T> _list<T>(dynamic data, T Function(Map<String, dynamic>) read) =>
      [for (final e in data as List) read(e as Map<String, dynamic>)];

  @override
  Future<List<Plan>> plans() async => _list(await _send('GET', '/plans/'), Plan.fromJson);

  @override
  Future<DataUsage> usage() async => DataUsage.fromJson(await _send('GET', '/usage/') as Map<String, dynamic>);

  @override
  Future<List<Device>> devices() async => _list(await _send('GET', '/devices/'), Device.fromJson);

  @override
  Future<void> removeDevice(int id) => _send('DELETE', '/devices/$id/');

  @override
  Future<List<Payment>> payments() async => _list(await _send('GET', '/payments/'), Payment.fromJson);

  @override
  Future<InfoPage> page(String slug) async =>
      InfoPage.fromJson(await _send('GET', '/pages/${Uri.encodeComponent(slug)}/') as Map<String, dynamic>);

  @override
  Future<void> savePushToken(String token, String lang) => _send('PUT', '/push/', {'token': token, 'lang': lang});

  @override
  Future<void> deletePushToken() => _send('DELETE', '/push/');
}

/// Made-up data, so the whole app can be used with no backend.
class DemoRepository implements Repository {
  static const _account = Account(name: 'Asha Mushi', contact: 'asha@example.com');
  Future<void> _wait() => Future<void>.delayed(const Duration(milliseconds: 600));

  @override
  Future<void> requestOtp(String phone, {String? name, String? email}) => _wait();
  @override
  Future<Account> verifyOtp(String phone, String code) => _wait().then((_) => _account);
  @override
  Future<Account> loginEmail(String email, String password) => _wait().then((_) => _account);
  @override
  Future<void> requestReset(String email) => _wait();
  @override
  Future<Account> guest() async => const Account(name: '', contact: '');
  @override
  Future<Account> loginGoogle(String idToken) => _wait().then((_) => _account);
  @override
  Future<Account> me() async => _account;
  @override
  Future<void> logout() async {}
  @override
  Future<void> deleteAccount() => _wait();

  @override
  Future<List<VpnServer>> servers() => _wait().then((_) => demoServers);

  @override
  Future<TunnelConfig> tunnelConfig(String serverId, String publicKey) async => const TunnelConfig(
        addresses: ['10.8.0.14/32'],
        dns: ['10.8.0.1'],
        serverPublicKey: 'DEMO',
        endpoint: 'demo.invalid:51820',
      );

  @override
  Future<List<Plan>> plans() => _wait().then((_) => demoPlans);

  @override
  Future<DataUsage> usage() => _wait().then((_) => const DataUsage(today: 182 * 1000 * 1000, dailyLimit: 500 * 1000 * 1000));

  final _devices = [
    Device(id: 1, thisPhone: true, added: DateTime(2026, 11, 2), lastUsed: DateTime.now()),
    Device(id: 2, thisPhone: false, added: DateTime(2026, 9, 14), lastUsed: DateTime(2026, 12, 20)),
  ];

  @override
  Future<List<Device>> devices() => _wait().then((_) => List.unmodifiable(_devices));

  @override
  Future<void> removeDevice(int id) => _wait().then((_) => _devices.removeWhere((d) => d.id == id));

  @override
  Future<List<Payment>> payments() => _wait().then((_) => [
        Payment(id: 1, planEn: '1 month', planSw: 'Mwezi 1', amount: 8000, status: 'paid', created: DateTime(2026, 12, 1)),
        Payment(id: 2, planEn: '1 week', planSw: 'Wiki 1', amount: 2500, status: 'refunded', created: DateTime(2026, 11, 3)),
      ]);

  @override
  Future<InfoPage> page(String slug) => _wait().then((_) => InfoPage(
        titleEn: slug,
        titleSw: slug,
        bodyEn: '# Demo\nThe real text comes from the panel, under Pages.\n\nStart a line with # for a heading.',
        bodySw: '# Mfano\nMaandishi halisi yanatoka kwenye paneli, chini ya Pages.\n\nAnza mstari kwa # kupata kichwa.',
      ));

  @override
  Future<void> savePushToken(String token, String lang) async {}

  @override
  Future<void> deletePushToken() async {}
}

const demoPlans = [
  Plan(code: 'day', nameEn: '1 day', nameSw: 'Siku 1', price: 500, days: 1),
  Plan(code: 'week', nameEn: '1 week', nameSw: 'Wiki 1', price: 2500, days: 7, renews: true),
  Plan(code: 'month', nameEn: '1 month', nameSw: 'Mwezi 1', price: 8000, days: 30, renews: true),
  Plan(code: 'year', nameEn: '1 year', nameSw: 'Mwaka 1', price: 75000, days: 365, renews: true),
];

const demoServers = [
  VpnServer(id: 'ke', nameEn: 'Kenya', nameSw: 'Kenya', city: 'Nairobi', flag: 'ke', lon: 37, lat: -1, load: 38, recommended: true, ms: 24),
  VpnServer(id: 'tz', nameEn: 'Tanzania', nameSw: 'Tanzania', city: 'Dar es Salaam', flag: 'tz', lon: 39, lat: -7, load: 74, recommended: true, ms: 12),
  VpnServer(id: 'za', nameEn: 'South Africa', nameSw: 'Afrika Kusini', city: 'Johannesburg', flag: 'za', lon: 28, lat: -26, load: 45, recommended: true, ms: 68),
  VpnServer(id: 'de', nameEn: 'Germany', nameSw: 'Ujerumani', city: 'Frankfurt', flag: 'de', lon: 9, lat: 50, load: 52, premium: true, ms: 148),
  VpnServer(id: 'nl', nameEn: 'Netherlands', nameSw: 'Uholanzi', city: 'Amsterdam', flag: 'nl', lon: 5, lat: 52, load: 31, ms: 152),
  VpnServer(id: 'gb', nameEn: 'United Kingdom', nameSw: 'Uingereza', city: 'London', flag: 'gb', lon: -1, lat: 52, load: 66, premium: true, ms: 161),
  VpnServer(id: 'sg', nameEn: 'Singapore', nameSw: 'Singapoo', city: 'Singapore', flag: 'sg', lon: 104, lat: 1, load: 24, premium: true, ms: 187),
  VpnServer(id: 'us', nameEn: 'United States', nameSw: 'Marekani', city: 'New York', flag: 'us', lon: -74, lat: 41, load: 83, premium: true, ms: 238),
];
