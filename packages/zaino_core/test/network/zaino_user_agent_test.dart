import 'dart:io';

import 'package:checks/checks.dart';
import 'package:zaino_core/network/zaino_user_agent.dart';
import 'package:test/test.dart';

void main() {
  group('ZainoUserAgent', () {
    test('builds a product and app-version token', () {
      check(ZainoUserAgent.build(appVersion: ' 3.4.3 '))
          .equals('Zaino/3.4.3');
    });

    test('sanitizes characters that are invalid in a product token', () {
      check(ZainoUserAgent.build(appVersion: '3.4 beta/1'))
          .equals('Zaino/3.4-beta-1');
    });

    test('falls back to the product name when the version is empty', () {
      check(ZainoUserAgent.build(appVersion: '   ')).equals('Zaino');
    });

    test('configure updates the process-wide identity', () {
      addTearDown(() => ZainoUserAgent.configure(appVersion: ''));

      ZainoUserAgent.configure(appVersion: '9.8.7');

      check(ZainoUserAgent.value).equals('Zaino/9.8.7');
    });

    test('runtime fallback matches dart:io', () {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      check(ZainoUserAgent.runtimeDefaultValue).equals(client.userAgent);
    });

    test('replaces case variants with one canonical header', () {
      final original = <String, String>{
        'user-agent': 'spoofed',
        'X-Custom': 'value',
      };

      final merged = ZainoUserAgent.mergeHeaders(original);

      check(merged[ZainoUserAgent.headerName]).equals(ZainoUserAgent.value);
      check(merged.keys.where(ZainoUserAgent.isHeaderName))
          .deepEquals([ZainoUserAgent.headerName]);
      check(merged['X-Custom']).equals('value');
      check(original['user-agent']).equals('spoofed');
    });
  });
}
