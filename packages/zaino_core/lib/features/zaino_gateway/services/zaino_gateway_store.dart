import 'dart:convert';

import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';
import 'package:zaino_core/services/secure_credential_storage.dart';

/// Persists the one Zaino Gateway account and the endpoint it belongs to.
///
/// STORAGE LAYOUT, and why it is shaped this way:
///
///  - The account (which contains the `zn-` key) lives in the platform
///    keychain/keystore, next to the Open WebUI token. It is never written to
///    preferences, which are a plain file.
///  - The endpoint lives in preferences. It is not a secret, and putting it in
///    the keychain would make a self-hosted deployment's URL unreadable during
///    a cold start that needs it before the keychain is unlocked.
///
/// Persisting the account here rather than as a `DirectConnectionProfile` is
/// deliberate: a profile is a user-editable record with an editor, a delete
/// button, and an origin-swap credential rule. The gateway account is the
/// product's own session — it is minted by the device flow and retired by
/// signing out, and nothing in the app may edit its URL or key by hand.
final class ZainoGatewayStore {
  ZainoGatewayStore({required SecureCredentialStorage storage})
    : _storage = storage;

  final SecureCredentialStorage _storage;

  /// Reads the stored account, or null when signed out.
  ///
  /// A corrupt or truncated record is treated as signed out and deleted rather
  /// than thrown: a bad row must not brick the app's first frame. The delete
  /// is best-effort for the same reason.
  Future<ZainoGatewayAccount?> readAccount() async {
    final raw = await _storage.readZainoGatewayAccount();
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('Not an object.');
      return ZainoGatewayAccount.fromJson(decoded.cast<String, Object?>());
    } on FormatException {
      await _storage.deleteZainoGatewayAccount().catchError((_) {});
      return null;
    }
  }

  Future<void> saveAccount(ZainoGatewayAccount account) =>
      _storage.saveZainoGatewayAccount(jsonEncode(account.toJson()));

  Future<void> clearAccount() => _storage.deleteZainoGatewayAccount();

  /// Reads the configured endpoint, defaulting to production.
  ZainoGatewayEndpoint readEndpoint() {
    final raw = _storage.readZainoGatewayEndpoint();
    if (raw == null || raw.trim().isEmpty) {
      return const ZainoGatewayEndpoint();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const ZainoGatewayEndpoint();
      return ZainoGatewayEndpoint.fromJson(decoded.cast<String, Object?>());
    } on FormatException {
      return const ZainoGatewayEndpoint();
    }
  }

  Future<void> saveEndpoint(ZainoGatewayEndpoint endpoint) =>
      _storage.saveZainoGatewayEndpoint(jsonEncode(endpoint.toJson()));
}
