import 'package:flutter_test/flutter_test.dart';
import 'package:ngao_vpn/core/format.dart';
import 'package:ngao_vpn/data/models.dart';

void main() {
  const config = TunnelConfig(
      addresses: ['10.8.0.14/32'], dns: ['10.8.0.1'], serverPublicKey: 'PUB', endpoint: 'vpn.example.com:51820');

  test('writes a complete WireGuard configuration', () {
    final text = config.toWgQuick(privateKey: 'PRIV');
    expect(looksLikeWireGuard(text), isTrue);
    expect(text, contains('DNS = 10.8.0.1'));
    expect(text, contains('AllowedIPs = 0.0.0.0/0, ::/0'));
    expect(text, isNot(contains('ExcludedApplications')));
    expect(addressIn(text), '10.8.0.14');
  });

  test('custom DNS replaces the server’s, and direct apps are excluded', () {
    final text = config.toWgQuick(privateKey: 'PRIV', customDns: ['1.1.1.1'], directApps: ['com.bank', 'com.money']);
    expect(text, contains('DNS = 1.1.1.1\n'));
    expect(text, isNot(contains('10.8.0.1\n')));
    expect(text, contains('ExcludedApplications = com.bank, com.money'));
  });

  test('refuses incomplete configurations', () {
    expect(looksLikeWireGuard(''), isFalse);
    expect(looksLikeWireGuard('[Interface]\nPrivateKey = x\n[Peer]\nPublicKey = y'), isFalse);
  });

  test('reads Tanzanian phone numbers', () {
    for (final ok in ['712345678', '0712 345 678', '+255 712-345-678']) {
      expect(normalisePhone(ok), '+255712345678');
    }
    for (final bad in ['', '71234567', '812345678', '+254712345678']) {
      expect(normalisePhone(bad), isNull, reason: bad);
    }
  });

  test('checks DNS addresses', () {
    expect(parseDns(''), isEmpty);
    expect(parseDns('1.1.1.1, 2606:4700:4700::1111'), hasLength(2));
    expect(parseDns('example.com'), isNull);
    expect(parseDns('1.1.1.1,8.8.8.8,9.9.9.9'), isNull);
  });

  test('formats time, money and data', () {
    expect(clock(const Duration(hours: 1, minutes: 2, seconds: 3)), '01:02:03');
    expect([money(500), money(8000), money(1234567)], ['500', '8,000', '1,234,567']);
    expect(bytes(642000000), ('642', 'MB'));
    expect(bytes(11800000000), ('11.8', 'GB'));
  });
}
