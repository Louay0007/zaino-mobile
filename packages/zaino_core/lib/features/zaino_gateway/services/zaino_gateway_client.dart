import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:zaino_core/features/direct_connections/models/direct_completion.dart';
import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';

/// Talks to the Zaino Gateway product endpoints: device sign-in, quota, and
/// the model list.
///
/// WHAT THIS DOES NOT DO: it never speaks the chat protocol. Chat goes through
/// `openai_compatible_adapter` against the `zn-` key, so there is exactly one
/// inference path and it is the one the gateway meters. A second path here
/// would be a second bill — and the invisible kind.
///
/// NOTHING SECRET IS EVER LOGGED. The key, the device code, and raw bodies are
/// excluded from every log line and exception message.
final class ZainoGatewayClient {
  ZainoGatewayClient({
    required ZainoGatewayEndpoint endpoint,
    Dio? dio,
    this.pollTimeout = const Duration(seconds: 20),
  }) : _endpoint = endpoint,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 20),
               sendTimeout: const Duration(seconds: 15),
               // Status codes are read, not thrown: the device flow's
               // pending / expired / denied answers are all 400s and are
               // meaningful rather than exceptional.
               validateStatus: (_) => true,
               headers: <String, dynamic>{
                 'Accept': 'application/json',
                 'Content-Type': 'application/json',
               },
             ),
           );

  final ZainoGatewayEndpoint _endpoint;
  final Dio _dio;
  final Duration pollTimeout;

  ZainoGatewayEndpoint get endpoint => _endpoint;

  // ── Device authorization ────────────────────────────────────────────────

  /// Starts a device authorization. One network call, no session.
  Future<ZainoDeviceAuthorization> requestDeviceAuthorization() async {
    final response = await _post(_endpoint.deviceAuthorizationUrl);
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not start sign-in');
    }
    return ZainoDeviceAuthorization.fromJson(_asMap(response.data));
  }

  /// Polls once. Callers own the loop and the interval; this method is
  /// deliberately one-shot so a UI can show real state between attempts.
  Future<ZainoDeviceTokenResult> pollDeviceToken(String deviceCode) async {
    final response = await _post(
      _endpoint.deviceTokenUrl,
      body: <String, Object?>{'device_code': deviceCode},
    );
    final map = _asMapOrNull(response.data);
    if (response.statusCode == 200 && map != null && map['token'] != null) {
      return ZainoDeviceTokenGranted.fromJson(map);
    }
    if (map == null) {
      return ZainoDeviceTokenFailed(
        error: ZainoDeviceFlowError.unknown,
        message: response.statusCode == 200
            ? 'The sign-in server sent an empty response.'
            : 'The sign-in server is unavailable (${response.statusCode}).',
      );
    }
    final failed = ZainoDeviceTokenFailed.fromJson(map);
    if (failed.error.isTransient) {
      return ZainoDeviceTokenPending(
        slowDown: failed.error == ZainoDeviceFlowError.slowDown,
      );
    }
    return failed;
  }

  /// Runs the device flow to completion.
  ///
  /// [onAuthorization] is awaited before the first poll so the caller can
  /// render the code and open the approval URL — polling a code nobody has
  /// been shown only burns the 15-minute window.
  ///
  /// Cancelling [cancelToken] stops the loop without consuming the code; the
  /// portal expires it on its own schedule.
  ///
  /// Prefer [pollDeviceFlow] when the caller already holds an authorization:
  /// this method requests its own, so calling it alongside a displayed code
  /// creates a second, different code that nobody approves.
  Future<ZainoDeviceTokenResult> runDeviceFlow({
    required Future<void> Function(ZainoDeviceAuthorization authorization)
    onAuthorization,
    CancelToken? cancelToken,
    DateTime Function()? now,
  }) async {
    final clock = now ?? DateTime.now;
    final authorization = await requestDeviceAuthorization();
    await onAuthorization(authorization);
    return pollDeviceFlow(authorization, cancelToken: cancelToken, now: clock);
  }

  /// Polls one already-issued [authorization] until it is approved, denied, or
  /// expires.
  ///
  /// THE INVARIANT THIS EXISTS FOR: the code polled is the code displayed.
  /// [runDeviceFlow] mints its own authorization, so a UI that shows a code and
  /// then calls it approves one row while polling another — the person sees
  /// success in the browser and a permanent spinner in the app.
  Future<ZainoDeviceTokenResult> pollDeviceFlow(
    ZainoDeviceAuthorization authorization, {
    CancelToken? cancelToken,
    DateTime Function()? now,
  }) async {
    final clock = now ?? DateTime.now;
    var interval = Duration(seconds: authorization.interval.clamp(1, 60));
    final deadline = clock().add(Duration(seconds: authorization.expiresIn));

    while (true) {
      if (cancelToken?.isCancelled ?? false) {
        return const ZainoDeviceTokenFailed(
          error: ZainoDeviceFlowError.unknown,
          message: 'Sign-in was cancelled.',
        );
      }
      if (!clock().isBefore(deadline)) {
        return const ZainoDeviceTokenFailed(
          error: ZainoDeviceFlowError.expiredToken,
          message: 'The sign-in code expired. Start again to get a new one.',
        );
      }

      // A plain `Future.delayed` cannot be interrupted: cancelling sign-in
      // would still hold a live timer for up to the poll interval, which keeps
      // the app awake and, in tests, trips the pending-timer invariant. Race
      // the wait against cancellation so cancelling returns immediately.
      await _waitOrCancel(interval, cancelToken);
      if (cancelToken?.isCancelled ?? false) {
        return const ZainoDeviceTokenFailed(
          error: ZainoDeviceFlowError.unknown,
          message: 'Sign-in was cancelled.',
        );
      }

      final result = await pollDeviceToken(authorization.deviceCode);
      switch (result) {
        case ZainoDeviceTokenGranted():
        case ZainoDeviceTokenFailed():
          return result;
        case ZainoDeviceTokenPending(:final slowDown):
          // RFC 8628 §3.5: back off by another interval, and keep backing off
          // on repeats. Ignoring this is what gets a client rate-limited away.
          if (slowDown) {
            interval = Duration(
              seconds: (interval.inSeconds * 2).clamp(1, 120),
            );
          }
      }
    }
  }

  /// Waits [duration], or returns sooner when [cancelToken] fires.
  static Future<void> _waitOrCancel(
    Duration duration,
    CancelToken? cancelToken,
  ) {
    if (cancelToken == null) return Future<void>.delayed(duration);
    final completer = Completer<void>();
    final timer = Timer(duration, () {
      if (!completer.isCompleted) completer.complete();
    });
    cancelToken.whenCancel
        .then((_) {
          timer.cancel();
          if (!completer.isCompleted) completer.complete();
        })
        .catchError((_) {});
    return completer.future;
  }

  // ── Quota ───────────────────────────────────────────────────────────────

  /// Reads the account's per-alias quota for the current window.
  ///
  /// [alias] names an alias to pre-check. When it is already spent the portal
  /// answers 429 here rather than letting the app spend a request the gateway
  /// will refuse a moment later.
  Future<ZainoGatewayUsage> fetchUsage({
    required String apiKey,
    String? alias,
  }) async {
    final uri = alias == null || alias.trim().isEmpty
        ? _endpoint.usageUrl
        : '${_endpoint.usageUrl}?model=${Uri.encodeQueryComponent(alias.trim())}';
    final response = await _get(
      uri,
      headers: <String, dynamic>{'Authorization': 'Bearer $apiKey'},
    );
    final map = _asMapOrNull(response.data);
    return switch (response.statusCode) {
      200 when map != null => ZainoGatewayUsage.fromJson(map),
      // 429 carries the same quota envelope: an exhausted alias is a normal
      // state to render, not an error to throw.
      429 when map != null => ZainoGatewayUsage.fromJson(<String, Object?>{
        ..._nestedErrorMap(map),
      }),
      401 => throw const ZainoGatewayException(
        kind: ZainoGatewayFailure.unauthorized,
        message: 'This key is no longer valid. Sign in again.',
      ),
      _ => throw _transportError(response, 'Could not read usage'),
    };
  }

  /// Confirms a key works and returns the aliases it may use, by asking the
  /// gateway itself (`GET /models`). The gateway allowlist is the truth: the
  /// portal's plan list and the gateway's allowlist are pushed from one rule,
  /// but only this call proves the key is live right now.
  Future<List<String>> listAliases(String apiKey) async {
    final response = await _get(
      '${_trimSlash(_endpoint.apiBaseUrl)}/models',
      headers: <String, dynamic>{'Authorization': 'Bearer $apiKey'},
    );
    if (response.statusCode == 401) {
      throw const ZainoGatewayException(
        kind: ZainoGatewayFailure.unauthorized,
        message: 'This key is no longer valid. Sign in again.',
      );
    }
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not list models');
    }
    final body = response.data;
    final list = body is Map
        ? (body['data'] ?? body['models'])
        : body is List
        ? body
        : null;
    if (list is! List) {
      throw const ZainoGatewayException(
        kind: ZainoGatewayFailure.unexpected,
        message: 'The gateway returned an unexpected model list.',
      );
    }
    return <String>[
      for (final item in list)
        if (item is Map && item['id'] != null) item['id'].toString().trim(),
    ].where((id) => id.isNotEmpty).toList(growable: false);
  }

  // ── Account lifecycle ───────────────────────────────────────────────────

  /// Deletes the signed-in account and everything the portal holds for it.
  ///
  /// REQUIRED BY BOTH STORES, not a nice-to-have: App Store Guideline
  /// 5.1.1(v) and Google Play's User Data policy both require that an app
  /// which creates accounts must let the person delete them from inside the
  /// app. Signing out is not deletion — it only forgets the key.
  ///
  /// The portal is the source of truth for what "deleted" means (chats,
  /// memories, projects, schedules, attachments). This call asks it to do
  /// that; the caller then wipes the local keychain entry. A 404 is treated
  /// as success: the account is already gone, which is the outcome asked
  /// for, and failing here would strand a person who cannot delete.
  Future<void> deleteAccount({required String apiKey}) async {
    final response = await _delete(
      _endpoint.accountUrl,
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode == 200 ||
        response.statusCode == 202 ||
        response.statusCode == 204 ||
        response.statusCode == 404) {
      return;
    }
    throw _transportError(response, 'Could not delete the account');
  }

  // ── Portal chat history (sync surface, no inference) ──────────────────
  //
  // These call the portal's conversation endpoints with the device key.
  // They move STORED rows only: inference stays on the /v1 path above, so
  // there is still exactly one bill. The mobile app pulls the web sidebar
  // into its local store and mirrors each completed local turn back, so a
  // chat started on either surface shows on the other.

  Map<String, dynamic> _authHeaders(String apiKey) => <String, dynamic>{
    'Authorization': 'Bearer $apiKey',
  };

  String get _conversationsUrl =>
      '${_trimSlash(_endpoint.portalBaseUrl)}/api/chat/conversations';

  /// The signed-in user's portal conversations, newest activity first.
  Future<List<ZainoPortalConversation>> listPortalConversations({
    required String apiKey,
  }) async {
    final response = await _get(
      _conversationsUrl,
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not list chats');
    }
    final list = _asMapOrNull(response.data)?['conversations'];
    if (list is! List) {
      throw const ZainoGatewayException(
        kind: ZainoGatewayFailure.unexpected,
        message: 'The portal returned an unexpected chat list.',
      );
    }
    return <ZainoPortalConversation>[
      for (final item in list)
        if (item is Map)
          ZainoPortalConversation.fromJson(item.cast<String, Object?>()),
    ].where((c) => c.id.isNotEmpty).toList(growable: false);
  }

  /// One portal conversation with its turns, oldest first.
  Future<ZainoPortalConversationDetail> getPortalConversation({
    required String apiKey,
    required String conversationId,
  }) async {
    final response = await _get(
      '$_conversationsUrl/$conversationId',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not load the chat');
    }
    return ZainoPortalConversationDetail.fromJson(_asMap(response.data));
  }

  /// Creates the portal row a local conversation will mirror into.
  Future<ZainoPortalConversation> createPortalConversation({
    required String apiKey,
    required String alias,
    required String firstMessage,
  }) async {
    final response = await _post(
      _conversationsUrl,
      headers: _authHeaders(apiKey),
      body: <String, Object?>{'alias': alias, 'firstMessage': firstMessage},
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _transportError(response, 'Could not create the chat');
    }
    return ZainoPortalConversation.fromJson(_asMap(response.data));
  }

  /// Appends finished turns to a portal conversation, in order.
  /// Returns the portal message ids, aligned with [messages].
  Future<List<String>> appendPortalMessages({
    required String apiKey,
    required String conversationId,
    required List<Map<String, Object?>> messages,
  }) async {
    final response = await _post(
      '$_conversationsUrl/$conversationId/messages',
      headers: _authHeaders(apiKey),
      body: <String, Object?>{'messages': messages},
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _transportError(response, 'Could not sync the chat');
    }
    final ids = _asMapOrNull(response.data)?['ids'];
    return <String>[
      if (ids is List)
        for (final id in ids)
          if (id is String && id.isNotEmpty) id,
    ];
  }

  /// Moves a portal conversation into (or out of, with null) a project.
  Future<void> setPortalConversationProject({
    required String apiKey,
    required String conversationId,
    required String? projectId,
  }) async {
    final response = await _dio.put<Object?>(
      '$_conversationsUrl/$conversationId/project',
      data: <String, Object?>{'projectId': projectId},
      options: Options(headers: _authHeaders(apiKey)),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not move the chat');
    }
  }

  /// Archives a portal conversation (the web sidebar's delete).
  Future<void> archivePortalConversation({
    required String apiKey,
    required String conversationId,
  }) async {
    final response = await _delete(
      '$_conversationsUrl/$conversationId',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not delete the chat');
    }
  }

  // ── Portal account state (instructions/memories/presets/projects) ─────

  String get _portalBase => _trimSlash(_endpoint.portalBaseUrl);

  /// Custom instructions (about-the-user + response style) for the account.
  Future<ZainoPortalInstructions> fetchPortalInstructions({
    required String apiKey,
  }) async {
    final response = await _get(
      '$_portalBase/api/chat/instructions',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not load instructions');
    }
    final raw = _asMapOrNull(response.data)?['instructions'];
    return ZainoPortalInstructions.fromJson(
      raw is Map ? raw.cast<String, Object?>() : const <String, Object?>{},
    );
  }

  Future<ZainoPortalInstructions> savePortalInstructions({
    required String apiKey,
    String? aboutUser,
    String? responseStyle,
  }) async {
    final response = await _dio.put<Object?>(
      '$_portalBase/api/chat/instructions',
      data: <String, Object?>{
        'aboutUser': ?aboutUser,
        'responseStyle': ?responseStyle,
      },
      options: Options(headers: _authHeaders(apiKey)),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not save instructions');
    }
    final raw = _asMapOrNull(response.data)?['instructions'];
    return ZainoPortalInstructions.fromJson(
      raw is Map ? raw.cast<String, Object?>() : const <String, Object?>{},
    );
  }

  Future<List<ZainoPortalMemory>> listPortalMemories({
    required String apiKey,
  }) async {
    final response = await _get(
      '$_portalBase/api/chat/memories',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not load memories');
    }
    final list = _asMapOrNull(response.data)?['memories'];
    if (list is! List) return const <ZainoPortalMemory>[];
    return <ZainoPortalMemory>[
      for (final item in list)
        if (item is Map)
          ZainoPortalMemory.fromJson(item.cast<String, Object?>()),
    ];
  }

  Future<ZainoPortalMemory?> addPortalMemory({
    required String apiKey,
    required String content,
    String? category,
  }) async {
    final response = await _post(
      '$_portalBase/api/chat/memories',
      headers: _authHeaders(apiKey),
      body: <String, Object?>{'content': content, 'category': ?category},
    );
    if (response.statusCode == 409) return null;
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _transportError(response, 'Could not save the memory');
    }
    final raw = _asMapOrNull(response.data)?['memory'];
    return raw is Map
        ? ZainoPortalMemory.fromJson(raw.cast<String, Object?>())
        : null;
  }

  Future<void> patchPortalMemory({
    required String apiKey,
    required String memoryId,
    String? content,
    String? category,
    bool? pinned,
  }) async {
    final response = await _dio.patch<Object?>(
      '$_portalBase/api/chat/memories/$memoryId',
      data: <String, Object?>{
        'content': ?content,
        'category': ?category,
        'pinned': ?pinned,
      },
      options: Options(headers: _authHeaders(apiKey)),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not update the memory');
    }
  }

  Future<void> deletePortalMemory({
    required String apiKey,
    required String memoryId,
  }) async {
    final response = await _delete(
      '$_portalBase/api/chat/memories/$memoryId',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not delete the memory');
    }
  }

  Future<void> clearPortalMemories({required String apiKey}) async {
    final response = await _delete(
      '$_portalBase/api/chat/memories',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not clear memories');
    }
  }

  /// Generation presets by scope (`''` global, or an alias scope).
  Future<Map<String, Map<String, Object?>>> fetchPortalPresets({
    required String apiKey,
  }) async {
    final response = await _get(
      '$_portalBase/api/chat/presets',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not load presets');
    }
    final raw = _asMapOrNull(response.data)?['presets'];
    if (raw is! Map) return const <String, Map<String, Object?>>{};
    return <String, Map<String, Object?>>{
      for (final entry in raw.entries)
        if (entry.value is Map)
          entry.key.toString(): (entry.value as Map).cast<String, Object?>(),
    };
  }

  Future<void> savePortalPreset({
    required String apiKey,
    required String scope,
    required Map<String, Object?> settings,
  }) async {
    final response = await _dio.put<Object?>(
      '$_portalBase/api/chat/presets',
      data: <String, Object?>{'scope': scope, 'settings': settings},
      options: Options(headers: _authHeaders(apiKey)),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not save the preset');
    }
  }

  Future<List<ZainoPortalProject>> listPortalProjects({
    required String apiKey,
  }) async {
    final response = await _get(
      '$_portalBase/api/chat/projects',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not load projects');
    }
    final list = _asMapOrNull(response.data)?['projects'];
    if (list is! List) return const <ZainoPortalProject>[];
    return <ZainoPortalProject>[
      for (final item in list)
        if (item is Map)
          ZainoPortalProject.fromJson(item.cast<String, Object?>()),
    ].where((p) => p.id.isNotEmpty).toList(growable: false);
  }

  Future<ZainoPortalProject> createPortalProject({
    required String apiKey,
    required String name,
    String? instructions,
    String? color,
  }) async {
    final response = await _post(
      '$_portalBase/api/chat/projects',
      headers: _authHeaders(apiKey),
      body: <String, Object?>{
        'name': name,
        'instructions': ?instructions,
        'color': ?color,
      },
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _transportError(response, 'Could not create the project');
    }
    final raw = _asMapOrNull(response.data)?['project'];
    return ZainoPortalProject.fromJson(
      raw is Map ? raw.cast<String, Object?>() : const <String, Object?>{},
    );
  }

  Future<void> patchPortalProject({
    required String apiKey,
    required String projectId,
    String? name,
    String? instructions,
    String? color,
  }) async {
    final response = await _dio.patch<Object?>(
      '$_portalBase/api/chat/projects/$projectId',
      data: <String, Object?>{
        'name': ?name,
        'instructions': ?instructions,
        'color': ?color,
      },
      options: Options(headers: _authHeaders(apiKey)),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not update the project');
    }
  }

  Future<void> deletePortalProject({
    required String apiKey,
    required String projectId,
  }) async {
    final response = await _delete(
      '$_portalBase/api/chat/projects/$projectId',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not delete the project');
    }
  }

  // ── Scheduled prompts ─────────────────────────────────────────────────

  Future<List<ZainoPortalSchedule>> listPortalSchedules({
    required String apiKey,
  }) async {
    final response = await _get(
      '$_portalBase/api/chat/scheduled',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not load schedules');
    }
    final list = _asMapOrNull(response.data)?['schedules'];
    if (list is! List) return const <ZainoPortalSchedule>[];
    return <ZainoPortalSchedule>[
      for (final item in list)
        if (item is Map)
          ZainoPortalSchedule.fromJson(item.cast<String, Object?>()),
    ];
  }

  Future<String> createPortalSchedule({
    required String apiKey,
    required String prompt,
    required int everyMinutes,
    String? alias,
    String? title,
    String? conversationId,
  }) async {
    final response = await _post(
      '$_portalBase/api/chat/scheduled',
      headers: _authHeaders(apiKey),
      body: <String, Object?>{
        'prompt': prompt,
        'everyMinutes': everyMinutes,
        'alias': ?alias,
        'title': ?title,
        'conversationId': ?conversationId,
      },
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _transportError(response, 'Could not create the schedule');
    }
    return _asMapOrNull(response.data)?['id']?.toString() ?? '';
  }

  Future<void> patchPortalSchedule({
    required String apiKey,
    required String scheduleId,
    required Map<String, Object?> patch,
  }) async {
    final response = await _dio.patch<Object?>(
      '$_portalBase/api/chat/scheduled/$scheduleId',
      data: patch,
      options: Options(headers: _authHeaders(apiKey)),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not update the schedule');
    }
  }

  Future<void> deletePortalSchedule({
    required String apiKey,
    required String scheduleId,
  }) async {
    final response = await _delete(
      '$_portalBase/api/chat/scheduled/$scheduleId',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not delete the schedule');
    }
  }

  Future<void> runPortalSchedule({
    required String apiKey,
    required String scheduleId,
  }) async {
    final response = await _post(
      '$_portalBase/api/chat/scheduled/$scheduleId/run',
      headers: _authHeaders(apiKey),
      body: const <String, Object?>{},
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _transportError(response, 'Could not run the schedule');
    }
  }

  // ── Sharing and feedback ──────────────────────────────────────────────

  /// Creates a share link; [appUrl] is the full web URL ready to paste.
  Future<({ZainoPortalShare share, String url})> createPortalShare({
    required String apiKey,
    required String conversationId,
    int? expiresInDays,
    bool isLive = false,
  }) async {
    final response = await _post(
      '$_portalBase/api/chat/conversations/$conversationId/share',
      headers: _authHeaders(apiKey),
      body: <String, Object?>{
        'expiresInDays': ?expiresInDays,
        if (isLive) 'isLive': true,
      },
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _transportError(response, 'Could not create the share link');
    }
    final map = _asMap(response.data);
    final rawShare = map['share'];
    final tokenPath = map['url']?.toString() ?? '';
    return (
      share: ZainoPortalShare.fromJson(
        rawShare is Map
            ? rawShare.cast<String, Object?>()
            : const <String, Object?>{},
      ),
      url: tokenPath.startsWith('http') ? tokenPath : '$_portalBase$tokenPath',
    );
  }

  Future<List<ZainoPortalShare>> listPortalShares({
    required String apiKey,
    required String conversationId,
  }) async {
    final response = await _get(
      '$_portalBase/api/chat/conversations/$conversationId/share',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not load share links');
    }
    final list = _asMapOrNull(response.data)?['shares'];
    if (list is! List) return const <ZainoPortalShare>[];
    return <ZainoPortalShare>[
      for (final item in list)
        if (item is Map)
          ZainoPortalShare.fromJson(item.cast<String, Object?>()),
    ];
  }

  Future<void> revokePortalShare({
    required String apiKey,
    required String conversationId,
    required String shareId,
  }) async {
    final response = await _delete(
      '$_portalBase/api/chat/conversations/$conversationId/share?shareId=$shareId',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not revoke the share link');
    }
  }

  /// Stores (or clears, with null) the caller's rating on one of their
  /// own messages.
  Future<void> setPortalMessageFeedback({
    required String apiKey,
    required String messageId,
    required String? rating,
    String? comment,
  }) async {
    final response = await _dio.put<Object?>(
      '$_portalBase/api/chat/messages/$messageId/feedback',
      data: <String, Object?>{'rating': rating, 'comment': ?comment},
      options: Options(headers: _authHeaders(apiKey)),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not save feedback');
    }
  }

  // ── Attachments and usage history ─────────────────────────────────────

  /// Uploads one file to the portal attachment store; returns its id for
  /// linking from an appended message.
  Future<String> uploadPortalAttachment({
    required String apiKey,
    required List<int> bytes,
    required String filename,
  }) async {
    try {
      final form = FormData.fromMap(<String, Object?>{
        'file': MultipartFile.fromBytes(bytes, filename: filename),
      });
      final response = await _dio.post<Object?>(
        '$_portalBase/api/attachments',
        data: form,
        options: Options(headers: _authHeaders(apiKey)),
      );
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw _transportError(response, 'Could not upload the file');
      }
      final raw = _asMapOrNull(response.data)?['attachment'];
      final id = raw is Map ? raw['id']?.toString() : null;
      if (id == null || id.isEmpty) {
        throw const ZainoGatewayException(
          kind: ZainoGatewayFailure.unexpected,
          message: 'The portal did not return the uploaded file.',
        );
      }
      return id;
    } on DioException catch (error) {
      throw _dioFailure(error);
    }
  }

  /// Per-day token usage for the account history chart.
  Future<List<ZainoUsageDay>> fetchPortalUsageHistory({
    required String apiKey,
    int days = 14,
  }) async {
    final response = await _get(
      '$_portalBase/api/device/usage/history?days=$days',
      headers: _authHeaders(apiKey),
    );
    if (response.statusCode != 200) {
      throw _transportError(response, 'Could not load usage history');
    }
    final list = _asMapOrNull(response.data)?['daily'];
    if (list is! List) return const <ZainoUsageDay>[];
    return <ZainoUsageDay>[
      for (final item in list)
        if (item is Map) ZainoUsageDay.fromJson(item.cast<String, Object?>()),
    ];
  }

  // ── Internals ───────────────────────────────────────────────────────────

  Future<Response<Object?>> _post(
    String url, {
    Map<String, Object?>? body,
    Map<String, dynamic>? headers,
  }) async {
    try {
      return await _dio.post<Object?>(
        url,
        data: body ?? const <String, Object?>{},
        options: headers == null ? null : Options(headers: headers),
      );
    } on DioException catch (error) {
      throw _dioFailure(error);
    }
  }

  Future<Response<Object?>> _delete(
    String url, {
    Map<String, dynamic>? headers,
  }) async {
    try {
      return await _dio.delete<Object?>(
        url,
        options: headers == null ? null : Options(headers: headers),
      );
    } on DioException catch (error) {
      throw _dioFailure(error);
    }
  }

  Future<Response<Object?>> _get(
    String url, {
    Map<String, dynamic>? headers,
  }) async {
    try {
      return await _dio.get<Object?>(url, options: Options(headers: headers));
    } on DioException catch (error) {
      throw _dioFailure(error);
    }
  }

  ZainoGatewayException _dioFailure(DioException error) {
    final kind = switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => ZainoGatewayFailure.timeout,
      DioExceptionType.connectionError => ZainoGatewayFailure.offline,
      DioExceptionType.badCertificate => ZainoGatewayFailure.tls,
      _ => ZainoGatewayFailure.unexpected,
    };
    return ZainoGatewayException(
      kind: kind,
      message: switch (kind) {
        ZainoGatewayFailure.timeout => 'The gateway took too long to answer.',
        ZainoGatewayFailure.offline =>
          'No connection to the gateway. Check your network.',
        ZainoGatewayFailure.tls =>
          'The gateway certificate could not be verified.',
        _ => 'Could not reach the gateway.',
      },
    );
  }

  ZainoGatewayException _transportError(
    Response<Object?> response,
    String fallback,
  ) {
    final map = _asMapOrNull(response.data);
    final error = map?['error'];
    final detail = error is Map
        ? error['message']?.toString()
        : error?.toString();
    return ZainoGatewayException(
      kind: switch (response.statusCode) {
        401 || 403 => ZainoGatewayFailure.unauthorized,
        402 => ZainoGatewayFailure.paymentRequired,
        429 => ZainoGatewayFailure.quota,
        final int code when code >= 500 => ZainoGatewayFailure.server,
        _ => ZainoGatewayFailure.unexpected,
      },
      statusCode: response.statusCode,
      message: detail == null || detail.trim().isEmpty
          ? fallback
          : detail.trim(),
    );
  }

  static Map<String, Object?> _asMap(Object? data) {
    final map = _asMapOrNull(data);
    if (map == null) {
      throw const ZainoGatewayException(
        kind: ZainoGatewayFailure.unexpected,
        message: 'The gateway returned an unexpected response.',
      );
    }
    return map;
  }

  /// Dio decodes JSON when the content type says so, and hands back a String
  /// when a proxy strips it. Both are real in production (the portal answers
  /// `application/json`; a captive portal does not), so parse instead of
  /// casting.
  static Map<String, Object?>? _asMapOrNull(Object? data) {
    if (data is Map) return data.cast<String, Object?>();
    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return decoded.cast<String, Object?>();
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  static Map<String, Object?> _nestedErrorMap(Map<String, Object?> map) {
    final error = map['error'];
    return error is Map ? error.cast<String, Object?>() : map;
  }

  static String _trimSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;
}

/// What went wrong, at the granularity the UI actually branches on.
enum ZainoGatewayFailure {
  /// The key is revoked, expired, or belongs to a suspended org.
  unauthorized,

  /// Signed in, but there is no live subscription. Distinct from
  /// [unauthorized] because the fix is "choose a plan", not "sign in again".
  paymentRequired,

  /// The account's allowance is spent. [ZainoGatewayUsage] carries the detail.
  quota,

  offline,
  timeout,
  tls,
  server,
  unexpected,
}

final class ZainoGatewayException implements Exception {
  const ZainoGatewayException({
    required this.kind,
    required this.message,
    this.statusCode,
  });

  final ZainoGatewayFailure kind;
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Classifies an inference failure that came back through the Direct adapter.
///
/// The gateway encodes the daily wall as a 403 whose message names the alias:
/// `Out of smart tokens for today — resets at midnight Tunis time.` That is the
/// single most common failure a customer will hit, and rendering it as a
/// generic "request failed" is the difference between a product and a raw
/// proxy. Returns null when [error] is not a recognized gateway wall.
ZainoQuotaWall? zainoQuotaWallFromProviderError(DirectProviderException error) {
  if (error.statusCode != 403 && error.statusCode != 429) return null;
  final message = error.message;
  final match = RegExp(
    r'Out of\s+([a-z]+)\s+tokens',
    caseSensitive: false,
  ).firstMatch(message);
  final lower = message.toLowerCase();
  final isQuota =
      match != null ||
      lower.contains('out of tokens') ||
      lower.contains('out of') && lower.contains('tokens for today');
  if (!isQuota) return null;
  return ZainoQuotaWall(
    alias: match?.group(1)?.toLowerCase(),
    resetsAtMidnightTunis: lower.contains('midnight tunis'),
    message: message,
  );
}

/// A spent daily allowance, as reported by the gateway.
final class ZainoQuotaWall {
  const ZainoQuotaWall({
    required this.alias,
    required this.resetsAtMidnightTunis,
    required this.message,
  });

  /// The alias the wall names, when the body named one. Null means the caller
  /// should fall back to whichever alias it requested.
  final String? alias;

  /// Tunis is UTC+1 year-round, so "midnight Tunis" is a real, computable
  /// instant — 23:00Z the same UTC day.
  final bool resetsAtMidnightTunis;

  final String message;
}
