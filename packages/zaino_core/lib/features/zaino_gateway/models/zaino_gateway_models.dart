/// Models for the Zaino Gateway product.
///
/// THE ONE RULE THIS FILE EXISTS TO KEEP: a customer only ever sees an alias
/// (`fast`, `smart`, `frontier`). The upstream model behind an alias can be
/// swapped by an operator without shipping a client, so any code that renders
/// a model name renders an alias label — never a wire value from the gateway.
/// This mirrors `portal/components/chat/aliases.ts`, which is the same promise
/// on the web side; if the two disagree, a customer sees two products.
///
/// Everything here is pure Dart: no Flutter, no I/O. The client in
/// `services/zaino_gateway_client.dart` owns the network.
library;

/// Canonical production origins. Overridable per [ZainoGatewayEndpoint] so a
/// self-hosted deployment (or a local stack during development) works without
/// a separate build.
const String kZainoGatewayDefaultApiBaseUrl = 'https://api.zaino-ai.com/v1';

/// Where device authorization and quota live. This is the *portal*, not the
/// API: signing in is a product action (it mints a key), and quota reads need
/// the org behind that key. The API host serves inference and nothing else.
const String kZainoGatewayDefaultPortalBaseUrl = 'https://zaino-ai.com';

/// The three served aliases, in display order (cheapest first).
///
/// This is a LADDER, not three peers: `frontier` is strictly the hardest /
/// slowest / most expensive rung. UI that renders them out of order turns a
/// price ladder into three unrelated buttons.
const List<String> kZainoTierAliases = <String>['fast', 'smart', 'frontier'];

/// Customer-facing copy for one alias.
///
/// [label] and [blurb] must match `portal/components/chat/aliases.ts`. The
/// fallback for an unknown alias is the alias itself — never a guess at a
/// prettier name, which is exactly how an upstream model name leaks.
final class ZainoTierAliasMeta {
  const ZainoTierAliasMeta({
    required this.alias,
    required this.label,
    required this.blurb,
    required this.rank,
  });

  final String alias;
  final String label;
  final String blurb;

  /// 1..3, for the tier ladder mark. Never used for ordering source of truth;
  /// [kZainoTierAliases] is.
  final int rank;
}

const Map<String, ZainoTierAliasMeta> kZainoTierAliasMeta =
    <String, ZainoTierAliasMeta>{
      'fast': ZainoTierAliasMeta(
        alias: 'fast',
        label: 'Fast',
        blurb: 'Quick answers, cheapest per token',
        rank: 1,
      ),
      'smart': ZainoTierAliasMeta(
        alias: 'smart',
        label: 'Smart',
        blurb: 'Balanced — the default',
        rank: 2,
      ),
      'frontier': ZainoTierAliasMeta(
        alias: 'frontier',
        label: 'Frontier',
        blurb: 'Hardest problems, slowest, most expensive',
        rank: 3,
      ),
    };

/// Display metadata for [alias], falling back to the raw alias.
///
/// An alias this build does not know about still renders (the gateway may add
/// a rung before the app ships) — it simply carries no marketing blurb.
ZainoTierAliasMeta zainoAliasMeta(String alias) {
  final normalized = alias.trim().toLowerCase();
  return kZainoTierAliasMeta[normalized] ??
      ZainoTierAliasMeta(
        alias: normalized,
        label: normalized,
        blurb: '',
        rank: 0,
      );
}

/// Whether [value] is one of the three aliases this build has copy for.
bool isKnownZainoTierAlias(String value) =>
    kZainoTierAliasMeta.containsKey(value.trim().toLowerCase());

/// Which gateway host pair this install talks to.
///
/// Two URLs rather than one because the split is real: inference is public and
/// key-authenticated, sign-in and quota are product endpoints on the portal.
/// A single-string endpoint could not express that, and a hardcoded pair could
/// not be pointed at a self-hosted deployment.
final class ZainoGatewayEndpoint {
  const ZainoGatewayEndpoint({
    this.apiBaseUrl = kZainoGatewayDefaultApiBaseUrl,
    this.portalBaseUrl = kZainoGatewayDefaultPortalBaseUrl,
  }) : assert(apiBaseUrl != '', 'apiBaseUrl is required'),
       assert(portalBaseUrl != '', 'portalBaseUrl is required');

  /// The OpenAI-compatible root a chat request is posted to. The adapter
  /// appends `chat/completions` and `models`.
  final String apiBaseUrl;

  /// The portal origin device authorization and quota live on.
  final String portalBaseUrl;

  String get deviceAuthorizationUrl =>
      '${_trimTrailingSlash(portalBaseUrl)}/api/auth/device';

  String get deviceTokenUrl =>
      '${_trimTrailingSlash(portalBaseUrl)}/api/auth/device/token';

  String get usageUrl => '${_trimTrailingSlash(portalBaseUrl)}/api/device/usage';

  /// The page a person opens to approve a device code. The portal builds this
  /// itself in `verification_url`; this getter exists for the copy fallback
  /// shown when the response omits the field.
  String deviceVerificationUrl(String userCode) =>
      '${_trimTrailingSlash(portalBaseUrl)}/device'
      '?user_code=${Uri.encodeQueryComponent(userCode)}';

  Map<String, Object?> toJson() => <String, Object?>{
    'apiBaseUrl': apiBaseUrl,
    'portalBaseUrl': portalBaseUrl,
  };

  factory ZainoGatewayEndpoint.fromJson(Map<String, Object?> json) {
    final api = json['apiBaseUrl']?.toString().trim();
    final portal = json['portalBaseUrl']?.toString().trim();
    return ZainoGatewayEndpoint(
      apiBaseUrl: api == null || api.isEmpty
          ? kZainoGatewayDefaultApiBaseUrl
          : api,
      portalBaseUrl: portal == null || portal.isEmpty
          ? kZainoGatewayDefaultPortalBaseUrl
          : portal,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ZainoGatewayEndpoint &&
      other.apiBaseUrl == apiBaseUrl &&
      other.portalBaseUrl == portalBaseUrl;

  @override
  int get hashCode => Object.hash(apiBaseUrl, portalBaseUrl);

  static String _trimTrailingSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;
}

/// One device authorization issued by the portal (RFC 8628 style).
///
/// [deviceCode] is the polling secret and exists only in memory and on the
/// wire. [userCode] is the short, human-transferable value shown alongside a
/// QR/link so the person can confirm the portal and the app are showing the
/// same request; it authorizes nothing on its own.
final class ZainoDeviceAuthorization {
  const ZainoDeviceAuthorization({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUrl,
    required this.expiresIn,
    required this.interval,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUrl;

  /// Seconds until the code dies. The portal issues 900 (15 minutes).
  final int expiresIn;

  /// Seconds the app must wait between polls. The portal issues 5 and the
  /// token endpoint answers `slow_down` if this is not respected.
  final int interval;

  DateTime expiresAtFrom(DateTime now) =>
      now.add(Duration(seconds: expiresIn));

  factory ZainoDeviceAuthorization.fromJson(Map<String, Object?> json) {
    final deviceCode = json['device_code']?.toString() ?? '';
    final userCode = json['user_code']?.toString() ?? '';
    if (deviceCode.isEmpty || userCode.isEmpty) {
      throw const FormatException('Device authorization response is missing codes.');
    }
    final expires = json['expires_in'];
    final interval = json['interval'];
    return ZainoDeviceAuthorization(
      deviceCode: deviceCode,
      userCode: userCode,
      // The portal owns this URL (it knows its own origin). Only fall back if
      // an older deployment omits it.
      verificationUrl: (json['verification_url']?.toString().trim().isNotEmpty ??
              false)
          ? json['verification_url']!.toString().trim()
          : const ZainoGatewayEndpoint().deviceVerificationUrl(userCode),
      expiresIn: expires is num ? expires.toInt() : 900,
      interval: interval is num ? interval.toInt() : 5,
    );
  }
}

/// Why a device token poll did not produce a key.
enum ZainoDeviceFlowError {
  /// Nobody has approved the code yet. Poll again after the interval.
  authorizationPending('authorization_pending'),

  /// The app polled faster than the issued interval. Back off.
  slowDown('slow_down'),

  /// The code aged out (15 minutes). Start a new authorization.
  expiredToken('expired_token'),

  /// The person explicitly declined.
  accessDenied('access_denied'),

  /// The code was already consumed, or never existed.
  invalidGrant('invalid_grant'),

  /// The account exists but has no live subscription. The portal answers 402:
  /// this is an entitlement wall, not a credentials problem, and the copy the
  /// user needs is "choose a plan", not "try again".
  paymentRequired('payment_required'),

  /// The account cannot use the gateway (suspended, unverified).
  forbidden('forbidden'),

  /// Anything else: validation, upstream 5xx, a network failure.
  unknown('unknown');

  const ZainoDeviceFlowError(this.wireCode);

  final String wireCode;

  /// Maps the portal's `error.code` to an outcome. Unknown codes land on
  /// [unknown] rather than being surfaced raw: a wire string is a stack trace
  /// leaking into a UI.
  static ZainoDeviceFlowError fromWire(Object? code) {
    final value = code?.toString() ?? '';
    for (final candidate in values) {
      if (candidate.wireCode == value) return candidate;
    }
    return switch (value) {
      'conflict' => unknown,
      'validation' => unknown,
      'not_found' => invalidGrant,
      'upstream' => unknown,
      'internal' => unknown,
      _ => unknown,
    };
  }

  /// Whether polling should continue without user action.
  bool get isTransient =>
      this == authorizationPending || this == slowDown;
}

/// The result of one token poll.
sealed class ZainoDeviceTokenResult {
  const ZainoDeviceTokenResult();
}

/// Approval has not happened yet (or the app must slow down). Poll again.
final class ZainoDeviceTokenPending extends ZainoDeviceTokenResult {
  const ZainoDeviceTokenPending({required this.slowDown});

  /// True when the portal said `slow_down`: the next poll must wait longer.
  final bool slowDown;
}

/// A key was minted. The plaintext is released exactly once, by the portal.
final class ZainoDeviceTokenGranted extends ZainoDeviceTokenResult {
  const ZainoDeviceTokenGranted({
    required this.apiKey,
    required this.models,
    this.userEmail,
    this.organizationName,
  });

  /// The `zn-` credential, stored in the keychain and never logged.
  final String apiKey;

  /// Aliases the plan entitles right now, spent ones included.
  final List<String> models;

  final String? userEmail;
  final String? organizationName;

  factory ZainoDeviceTokenGranted.fromJson(Map<String, Object?> json) {
    final token = json['token']?.toString() ?? '';
    if (!token.startsWith('zn-')) {
      // Fail closed. A key without the customer prefix means the boundary
      // the whole product rests on is not in place, so storing it would
      // produce 401s forever with no explanation.
      throw const FormatException('The server did not return a valid gateway key.');
    }
    return ZainoDeviceTokenGranted(
      apiKey: token,
      models: _stringList(json['models']),
      userEmail: _nestedString(json['user'], 'email'),
      organizationName: _nestedString(json['organization'], 'name'),
    );
  }
}

/// The poll failed and retrying will not help without user action.
final class ZainoDeviceTokenFailed extends ZainoDeviceTokenResult {
  const ZainoDeviceTokenFailed({required this.error, this.message});

  final ZainoDeviceFlowError error;

  /// The portal's own sentence, shown verbatim when the app has no better
  /// copy. Never a stack trace.
  final String? message;

  factory ZainoDeviceTokenFailed.fromJson(Map<String, Object?> json) {
    final error = json['error'];
    final map = error is Map ? error.cast<String, Object?>() : const <String, Object?>{};
    return ZainoDeviceTokenFailed(
      error: ZainoDeviceFlowError.fromWire(map['code']),
      message: map['message']?.toString(),
    );
  }
}

/// Per-alias quota for the signed-in account.
///
/// Derived entirely from the portal's `/api/device/usage`, which reads the same
/// `getAllowedModels` wall the gateway enforces against. The app must never
/// compute allowance itself: a second computation is a second opinion, and the
/// two drift the moment a plan changes.
final class ZainoGatewayUsage {
  const ZainoGatewayUsage({
    required this.planCode,
    required this.models,
    required this.tokenLimits,
    required this.tokensByModel,
    required this.remainingTokensByModel,
    required this.exhaustedModels,
    this.periodStart,
    this.periodEnd,
  });

  final String? planCode;

  /// Entitled aliases, in the portal's order.
  final List<String> models;

  /// Budget per alias. A missing or `0` entry means unlimited.
  final Map<String, int> tokenLimits;
  final Map<String, int> tokensByModel;
  final Map<String, int> remainingTokensByModel;
  final List<String> exhaustedModels;

  /// The window these numbers describe. A grandfathered paid subscription is
  /// metered per period, a new one per Tunis day, so the UI labels from these
  /// timestamps rather than saying "today".
  final DateTime? periodStart;
  final DateTime? periodEnd;

  bool isExhausted(String alias) =>
      exhaustedModels.contains(alias.trim().toLowerCase());

  int? remainingFor(String alias) =>
      remainingTokensByModel[alias.trim().toLowerCase()];

  int? limitFor(String alias) => tokenLimits[alias.trim().toLowerCase()];

  int usedFor(String alias) => tokensByModel[alias.trim().toLowerCase()] ?? 0;

  /// 0..1 for the meter, or null when the alias is unlimited.
  double? fractionUsedFor(String alias) {
    final limit = limitFor(alias);
    if (limit == null || limit <= 0) return null;
    return (usedFor(alias) / limit).clamp(0.0, 1.0);
  }

  factory ZainoGatewayUsage.fromJson(Map<String, Object?> json) {
    return ZainoGatewayUsage(
      planCode: json['planCode']?.toString(),
      models: _stringList(json['models']),
      tokenLimits: _intMap(json['tokenLimits']),
      tokensByModel: _intMap(json['tokensByModel']),
      remainingTokensByModel: _intMap(json['remainingTokensByModel']),
      exhaustedModels: _stringList(json['tokenExhausted']),
      periodStart: _date(json['periodStart']),
      periodEnd: _date(json['periodEnd']),
    );
  }

  /// An empty view for "not signed in" — never a fabricated all-zero wall,
  /// which would render every alias as exhausted.
  static const ZainoGatewayUsage unknown = ZainoGatewayUsage(
    planCode: null,
    models: <String>[],
    tokenLimits: <String, int>{},
    tokensByModel: <String, int>{},
    remainingTokensByModel: <String, int>{},
    exhaustedModels: <String>[],
  );
}

/// The account a stored key belongs to, as far as the app needs to show it.
final class ZainoGatewayAccount {
  const ZainoGatewayAccount({
    required this.apiKey,
    this.email,
    this.organizationName,
    this.planCode,
    this.signedInAt,
  });

  final String apiKey;
  final String? email;
  final String? organizationName;
  final String? planCode;
  final DateTime? signedInAt;

  /// The only part of the key ever rendered. The body is a live credential.
  String get maskedKey {
    if (apiKey.length <= 8) return 'zn-…';
    return 'zn-…${apiKey.substring(apiKey.length - 4)}';
  }

  ZainoGatewayAccount copyWith({
    String? planCode,
    String? email,
    String? organizationName,
  }) => ZainoGatewayAccount(
    apiKey: apiKey,
    email: email ?? this.email,
    organizationName: organizationName ?? this.organizationName,
    planCode: planCode ?? this.planCode,
    signedInAt: signedInAt,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'apiKey': apiKey,
    'email': email,
    'organizationName': organizationName,
    'planCode': planCode,
    'signedInAt': signedInAt?.toUtc().toIso8601String(),
  };

  factory ZainoGatewayAccount.fromJson(Map<String, Object?> json) {
    final key = json['apiKey']?.toString() ?? '';
    if (key.isEmpty) throw const FormatException('Stored gateway key is empty.');
    return ZainoGatewayAccount(
      apiKey: key,
      email: json['email']?.toString(),
      organizationName: json['organizationName']?.toString(),
      planCode: json['planCode']?.toString(),
      signedInAt: _date(json['signedInAt']),
    );
  }
}

List<String> _stringList(Object? value) {
  if (value is! Iterable) return const <String>[];
  return <String>[
    for (final item in value)
      if (item != null && item.toString().trim().isNotEmpty)
        item.toString().trim(),
  ];
}

Map<String, int> _intMap(Object? value) {
  if (value is! Map) return const <String, int>{};
  final result = <String, int>{};
  for (final entry in value.entries) {
    final key = entry.key?.toString();
    final raw = entry.value;
    if (key == null || key.isEmpty) continue;
    final number = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (number != null) result[key] = number;
  }
  return result;
}

DateTime? _date(Object? value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString())?.toLocal();
}

String? _nestedString(Object? value, String key) {
  if (value is! Map) return null;
  final nested = value[key]?.toString().trim();
  return nested == null || nested.isEmpty ? null : nested;
}
