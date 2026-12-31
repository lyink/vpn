import 'dart:io';

import 'package:flutter/foundation.dart';

@immutable
class VpnServer {
  const VpnServer({
    required this.id,
    required this.nameEn,
    required this.nameSw,
    required this.city,
    required this.flag,
    required this.lon,
    required this.lat,
    required this.load,
    this.premium = false,
    this.recommended = false,
    this.probeHost,
    this.probePort = 443,
    this.ms,
  });

  final String id, nameEn, nameSw, city;

  /// Two-letter country code, matching a file in assets/flags.
  final String flag;
  final double lon, lat;

  /// How busy the server is, 0 to 100.
  final int load;
  final bool premium, recommended;

  /// Where the app measures response time. Null when the server offers none.
  final String? probeHost;
  final int probePort;

  /// Response time in milliseconds, or null when it isn't known.
  final int? ms;

  String name(bool sw) => sw ? nameSw : nameEn;

  VpnServer withMs(int? value) => VpnServer(
        id: id,
        nameEn: nameEn,
        nameSw: nameSw,
        city: city,
        flag: flag,
        lon: lon,
        lat: lat,
        load: load,
        premium: premium,
        recommended: recommended,
        probeHost: probeHost,
        probePort: probePort,
        ms: value,
      );

  factory VpnServer.fromJson(Map<String, dynamic> j) => VpnServer(
        id: j['id'].toString(),
        nameEn: j['country_en'] as String,
        nameSw: (j['country_sw'] ?? j['country_en']) as String,
        city: j['city'] as String,
        flag: (j['country_code'] as String).toLowerCase(),
        lon: (j['longitude'] as num).toDouble(),
        lat: (j['latitude'] as num).toDouble(),
        load: (j['load'] as num).round().clamp(0, 100).toInt(),
        premium: j['premium'] as bool? ?? false,
        recommended: j['recommended'] as bool? ?? false,
        probeHost: j['probe_host'] as String?,
        probePort: j['probe_port'] as int? ?? 443,
      );
}

/// What the backend returns for one device on one server. The private key is
/// not part of it: that is made on the phone and never sent.
@immutable
class TunnelConfig {
  const TunnelConfig({
    required this.addresses,
    required this.dns,
    required this.serverPublicKey,
    required this.endpoint,
    this.presharedKey,
    this.allowedIps = const ['0.0.0.0/0', '::/0'],
    this.keepalive = 25,
  });

  final List<String> addresses, dns, allowedIps;
  final String serverPublicKey, endpoint;
  final String? presharedKey;
  final int keepalive;

  factory TunnelConfig.fromJson(Map<String, dynamic> j) {
    List<String> list(String key, [List<String> fallback = const []]) =>
        (j[key] as List?)?.map((e) => e.toString()).toList() ?? fallback;
    return TunnelConfig(
      addresses: list('addresses'),
      dns: list('dns'),
      serverPublicKey: j['server_public_key'] as String,
      endpoint: j['endpoint'] as String,
      presharedKey: j['preshared_key'] as String?,
      allowedIps: list('allowed_ips', const ['0.0.0.0/0', '::/0']),
      keepalive: j['keepalive'] as int? ?? 25,
    );
  }

  /// The wg-quick text that the WireGuard library reads.
  String toWgQuick({
    required String privateKey,
    List<String> customDns = const [],
    Iterable<String> directApps = const [],
  }) {
    final servers = customDns.isEmpty ? dns : customDns;
    return [
      '[Interface]',
      'PrivateKey = $privateKey',
      'Address = ${addresses.join(', ')}',
      if (servers.isNotEmpty) 'DNS = ${servers.join(', ')}',
      if (directApps.isNotEmpty) 'ExcludedApplications = ${directApps.join(', ')}',
      '',
      '[Peer]',
      'PublicKey = $serverPublicKey',
      if (presharedKey != null) 'PresharedKey = $presharedKey',
      'AllowedIPs = ${allowedIps.join(', ')}',
      'Endpoint = $endpoint',
      'PersistentKeepalive = $keepalive',
      '',
    ].join('\n');
  }
}

/// A first check on a pasted configuration. The WireGuard library does the
/// full one when it connects.
bool looksLikeWireGuard(String text) =>
    RegExp(r'^\s*\[Interface\]', multiLine: true, caseSensitive: false).hasMatch(text) &&
    RegExp(r'^\s*\[Peer\]', multiLine: true, caseSensitive: false).hasMatch(text) &&
    ['PrivateKey', 'Address', 'PublicKey', 'Endpoint', 'AllowedIPs'].every(
        (k) => RegExp('^\\s*$k\\s*=\\s*\\S+', multiLine: true, caseSensitive: false).hasMatch(text));

/// The first Address in a wg-quick text, without its /mask.
String? addressIn(String config) => RegExp(r'^\s*Address\s*=\s*([^\s,/]+)', multiLine: true, caseSensitive: false)
    .firstMatch(config)
    ?.group(1);

/// Reads "1.1.1.1, 9.9.9.9". Returns null when any part isn't an IP address.
List<String>? parseDns(String text) {
  final parts = text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  if (parts.length > 2 || parts.any((e) => InternetAddress.tryParse(e) == null)) return null;
  return parts;
}

/// Accepts 712345678, 0712 345 678 or +255712345678. Returns +255712345678,
/// or null when it isn't a Tanzanian mobile number.
String? normalisePhone(String text) {
  var digits = text.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('255') && digits.length == 12) digits = digits.substring(3);
  if (digits.startsWith('0') && digits.length == 10) digits = digits.substring(1);
  return RegExp(r'^[67]\d{8}$').hasMatch(digits) ? '+255$digits' : null;
}

bool validEmail(String text) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text.trim());

@immutable
class Account {
  const Account({required this.name, required this.contact, this.premium = false, this.expires});

  final String name, contact;
  final bool premium;
  final DateTime? expires;

  String get initials => name
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => String.fromCharCode(w.runes.first).toUpperCase())
      .join();

  Account withPremium(DateTime until) => Account(name: name, contact: contact, premium: true, expires: until);

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        name: j['name'] as String? ?? '',
        contact: (j['email'] ?? j['phone'] ?? '') as String,
        premium: j['premium'] as bool? ?? false,
        expires: DateTime.tryParse(j['premium_expires'] as String? ?? ''),
      );

  Map<String, dynamic> toJson() =>
      {'name': name, 'email': contact, 'premium': premium, 'premium_expires': expires?.toIso8601String()};
}

/// Something on sale in the Premium tab. GET /plans/
@immutable
class Plan {
  const Plan({
    required this.code,
    required this.nameEn,
    required this.nameSw,
    required this.price,
    required this.days,
    this.renews = false,
    this.currency = 'TZS',
  });

  final String code, nameEn, nameSw, currency;
  final int price, days;
  final bool renews;

  String name(bool sw) => sw ? nameSw : nameEn;

  /// Price per day, for picking the best value.
  double get perDay => price / days;

  factory Plan.fromJson(Map<String, dynamic> j) => Plan(
        code: j['code'] as String,
        nameEn: j['name_en'] as String,
        nameSw: (j['name_sw'] as String?) ?? j['name_en'] as String,
        price: (j['price'] as num).toInt(),
        days: (j['days'] as num).toInt(),
        renews: j['renews'] as bool? ?? false,
        currency: j['currency'] as String? ?? 'TZS',
      );
}

/// Data counted by the VPN servers today, in bytes. GET /usage/
@immutable
class DataUsage {
  const DataUsage({required this.today, this.dailyLimit});
  final int today;

  /// Null when there is no limit, as on Premium.
  final int? dailyLimit;

  bool get reached => dailyLimit != null && today >= dailyLimit!;

  /// From 0 to 1. Zero when there is no limit.
  double get share => dailyLimit == null || dailyLimit == 0 ? 0 : (today / dailyLimit!).clamp(0, 1).toDouble();

  DataUsage plus(int bytes) => DataUsage(today: today + (bytes > 0 ? bytes : 0), dailyLimit: dailyLimit);

  factory DataUsage.fromJson(Map<String, dynamic> j) =>
      DataUsage(today: (j['today'] as num).toInt(), dailyLimit: (j['daily_limit'] as num?)?.toInt());
}

/// One phone that has connected with this account. GET /devices/
@immutable
class Device {
  const Device({required this.id, required this.thisPhone, required this.added, required this.lastUsed});
  final int id;
  final bool thisPhone;
  final DateTime added, lastUsed;

  factory Device.fromJson(Map<String, dynamic> j) => Device(
        id: (j['id'] as num).toInt(),
        thisPhone: j['this_phone'] as bool? ?? false,
        added: DateTime.parse(j['added'] as String).toLocal(),
        lastUsed: DateTime.parse(j['last_used'] as String).toLocal(),
      );
}

/// GET /payments/
@immutable
class Payment {
  const Payment({
    required this.id,
    required this.planEn,
    required this.planSw,
    required this.amount,
    required this.status,
    required this.created,
    this.currency = 'TZS',
  });

  final int id, amount;
  final String planEn, planSw, currency;

  /// paid or refunded.
  final String status;
  final DateTime created;

  String plan(bool sw) => sw ? planSw : planEn;
  bool get refunded => status == 'refunded';

  factory Payment.fromJson(Map<String, dynamic> j) => Payment(
        id: (j['id'] as num).toInt(),
        planEn: j['plan_en'] as String,
        planSw: (j['plan_sw'] as String?) ?? j['plan_en'] as String,
        amount: (j['amount'] as num).toInt(),
        currency: j['currency'] as String? ?? 'TZS',
        status: j['status'] as String,
        created: DateTime.parse(j['created'] as String).toLocal(),
      );
}

/// Privacy policy, terms or help text. `GET /pages/<slug>/`
@immutable
class InfoPage {
  const InfoPage({required this.titleEn, required this.titleSw, required this.bodyEn, required this.bodySw});
  final String titleEn, titleSw, bodyEn, bodySw;

  String title(bool sw) => sw ? titleSw : titleEn;
  String body(bool sw) => sw && bodySw.trim().isNotEmpty ? bodySw : bodyEn;

  factory InfoPage.fromJson(Map<String, dynamic> j) => InfoPage(
        titleEn: j['title_en'] as String? ?? '',
        titleSw: (j['title_sw'] as String?) ?? j['title_en'] as String? ?? '',
        bodyEn: j['body_en'] as String? ?? '',
        bodySw: j['body_sw'] as String? ?? '',
      );
}

/// A page body split into headings (lines starting with #) and paragraphs
/// (separated by an empty line).
List<({bool heading, String text})> pageBlocks(String body) {
  final out = <({bool heading, String text})>[];
  final paragraph = <String>[];
  void flush() {
    if (paragraph.isNotEmpty) out.add((heading: false, text: paragraph.join('\n')));
    paragraph.clear();
  }

  for (final raw in body.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trimRight();
    if (line.trimLeft().startsWith('#')) {
      flush();
      final text = line.trimLeft().replaceFirst(RegExp(r'^#+\s*'), '');
      if (text.isNotEmpty) out.add((heading: true, text: text));
    } else if (line.trim().isEmpty) {
      flush();
    } else {
      paragraph.add(line);
    }
  }
  flush();
  return out;
}

@immutable
class InstalledApp {
  const InstalledApp(this.id, this.name);
  final String id, name;
}

@immutable
class LogEntry {
  const LogEntry(this.time, this.event, this.server);
  final DateTime time;

  /// connecting, connected, reconnecting, disconnected or failed.
  final String event;
  final String server;
}
