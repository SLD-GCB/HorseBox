import 'dart:convert';

import 'package:horsebox_backend/horsebox_backend.dart';
import 'package:test/test.dart';

void main() {
  test('parse import uri', () {
    final json = jsonEncode({
      'v': 1,
      'kind': 'sub',
      'name': 'alice',
      'panel': 'https://panel.example:8080',
      'pin': 'AA' * 32,
      'code': 'one-time',
    });
    final raw = 'horsebox://import/${base64Url.encode(utf8.encode(json)).replaceAll('=', '')}';
    final parsed = parseImportUri(raw);
    expect(parsed.kind, 'sub');
    expect(parsed.name, 'alice');
    expect(parsed.panel, 'https://panel.example:8080');
    expect(parsed.code, 'one-time');
    expect(parsed.pin.length, 64);
  });

  test('reject invalid pin', () {
    final json = jsonEncode({
      'v': 1,
      'kind': 'sub',
      'name': 'alice',
      'panel': 'https://panel.example:8080',
      'pin': 'bad',
      'code': 'one-time',
    });
    final raw = 'horsebox://import/${base64Url.encode(utf8.encode(json)).replaceAll('=', '')}';
    expect(() => parseImportUri(raw), throwsFormatException);
  });
}
