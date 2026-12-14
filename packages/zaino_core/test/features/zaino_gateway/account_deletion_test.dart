import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_client.dart';

/// A scripted portal that answers one DELETE and records what it was sent.
final class _DeleteAdapter implements HttpClientAdapter {
  _DeleteAdapter({required this.statusCode, this.body = '{}'});

  final int statusCode;
  final String body;
  final requests = <RequestOptions>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      body,
      statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }
}

ZainoGatewayClient _client(_DeleteAdapter adapter) {
  final dio = Dio(
    BaseOptions(
      validateStatus: (_) => true,
      headers: <String, dynamic>{
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    ),
  )..httpClientAdapter = adapter;
  return ZainoGatewayClient(
    endpoint: const ZainoGatewayEndpoint(),
    dio: dio,
  );
}

void main() {
  group('ZainoGatewayClient.deleteAccount', () {
    test('calls the portal account endpoint with the bearer key', () async {
      final adapter = _DeleteAdapter(statusCode: 204);
      await _client(adapter).deleteAccount(apiKey: 'zn-test-key');

      check(adapter.requests).length.equals(1);
      final request = adapter.requests.single;
      check(request.method).equals('DELETE');
      check(request.uri.toString()).equals(
        'https://zaino-ai.com/api/device/account',
      );
      check(request.headers['Authorization']).equals('Bearer zn-test-key');
    });

    test('treats 200, 202 and 204 as success', () async {
      for (final status in <int>[200, 202, 204]) {
        final adapter = _DeleteAdapter(statusCode: status);
        await _client(adapter).deleteAccount(apiKey: 'zn-test-key');
        check(adapter.requests).length.equals(1);
      }
    });

    test('treats 404 as success: the account is already gone', () async {
      final adapter = _DeleteAdapter(
        statusCode: 404,
        body: jsonEncode(<String, Object?>{
          'error': <String, Object?>{'message': 'Account not found'},
        }),
      );
      await _client(adapter).deleteAccount(apiKey: 'zn-test-key');
      check(adapter.requests).length.equals(1);
    });

    test('throws on a server failure so the UI can offer the web path', () {
      final adapter = _DeleteAdapter(
        statusCode: 500,
        body: jsonEncode(<String, Object?>{
          'error': <String, Object?>{'message': 'Portal exploded'},
        }),
      );
      check(
        _client(adapter).deleteAccount(apiKey: 'zn-test-key'),
      ).throws<ZainoGatewayException>();
    });

    test('throws unauthorized on a revoked key', () {
      final adapter = _DeleteAdapter(statusCode: 401);
      check(
        _client(adapter).deleteAccount(apiKey: 'zn-test-key'),
      ).throws<ZainoGatewayException>();
    });
  });

  group('ZainoGatewayEndpoint.accountUrl', () {
    test('derives from the portal origin, not the API origin', () {
      const endpoint = ZainoGatewayEndpoint(
        apiBaseUrl: 'https://api.example.test/v1',
        portalBaseUrl: 'https://portal.example.test',
      );
      check(endpoint.accountUrl).equals(
        'https://portal.example.test/api/device/account',
      );
    });

    test('tolerates a trailing slash on the portal origin', () {
      const endpoint = ZainoGatewayEndpoint(
        portalBaseUrl: 'https://portal.example.test/',
      );
      check(endpoint.accountUrl).equals(
        'https://portal.example.test/api/device/account',
      );
    });
  });

  group('kZainoAccountDeletionUrl', () {
    test('is an https URL on the portal origin', () {
      final uri = Uri.parse(kZainoAccountDeletionUrl);
      check(uri.scheme).equals('https');
      check(uri.host).equals('zaino-ai.com');
    });
  });
}
