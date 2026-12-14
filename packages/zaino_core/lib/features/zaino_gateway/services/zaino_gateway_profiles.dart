import 'package:zaino_core/features/direct_connections/models/direct_connection_profile.dart';
import 'package:zaino_core/features/zaino_gateway/models/zaino_gateway_models.dart';

/// Reserved identity of the Zaino Gateway connection.
///
/// It is a real `DirectConnectionProfile` at runtime — that is how chat,
/// attachments, streaming, history and cost all work without a second
/// transport — but it is NEVER stored in the direct-connection document.
/// Like Apple's app-managed profiles, it is synthesized on read and filtered
/// out of anything persisted, so the user cannot edit its URL, swap its key,
/// or delete it from a list.
const String kZainoGatewayProfileId = 'zaino-gateway';
const String kZainoGatewayProfileName = 'Zaino Gateway';

/// Whether [profile] is the product's own connection rather than a
/// user-configured one.
bool isZainoGatewayProfile(DirectConnectionProfile profile) =>
    profile.id == kZainoGatewayProfileId;

/// Whether [id] is the reserved gateway profile id.
bool isZainoGatewayProfileId(String id) => id == kZainoGatewayProfileId;

/// Gateway detection for code that only has an adapter key and a URL.
///
/// Kept here rather than on the profile model so the reserved identity lives in
/// exactly one place; [DirectConnectionProfile.isZainoGateway] forwards to it.
bool isZainoGatewayConnection({
  required String adapterKey,
  required String baseUrl,
}) {
  if (adapterKey != kOpenAiCompatibleAdapterKey) return false;
  final uri = Uri.tryParse(baseUrl.trim());
  if (uri == null) return false;
  return uri.host.toLowerCase() == 'api.zaino-ai.com';
}

/// Builds the profile chat dispatches through.
///
/// [account] and [usage] are what make it live: no account means no profile,
/// which is why signing out cleanly returns the app to the sign-in screen and
/// chat has nothing to send to.
///
/// The returned profile carries:
///  - `manualModelIds` = the entitled aliases, in ladder order. Manual ids are
///    an explicit "do not discover over the network" contract — chat must not
///    spend a request on `GET /models` before every send, and the aliases are
///    already known from the entitlement push.
///  - `modelIdPrefix` = `Zaino`, so the picker reads `Zaino.Smart` and a user
///    with a second provider can tell which one a model came from. The
///    adapter-owned display name stays the alias, which is the only name a
///    customer is promised.
DirectConnectionProfile? buildZainoGatewayProfile({
  required ZainoGatewayAccount account,
  required ZainoGatewayUsage usage,
  required ZainoGatewayEndpoint endpoint,
}) {
  final aliases = _entitledAliases(usage);
  if (aliases.isEmpty) return null;
  return DirectConnectionProfile(
    id: kZainoGatewayProfileId,
    name: kZainoGatewayProfileName,
    // The gateway is OpenAI-compatible on `/v1/chat/completions`, and the
    // portal translates `/v1/responses` at its own edge. Chat Completions is
    // the surface the perf audit measured as working; Responses is the one
    // that silently starves `max_tokens`.
    adapterKey: kOpenAiCompatibleAdapterKey,
    baseUrl: endpoint.apiBaseUrl,
    apiKey: account.apiKey,
    manualModelIds: aliases,
    enabled: true,
  );
}

/// Served aliases that are not chat models. The plan's model list carries
/// the embedding/rerank endpoints alongside the chat ladder; they are not
/// conversations and must never reach the chat model picker.
const Set<String> kZainoNonChatAliases = <String>{
  'embed',
  'embed-query',
  'rerank',
};

/// The aliases to offer, in ladder order, filtered to what the plan entitles.
///
/// Aliases outside [kZainoTierAliases] are appended in the portal's order
/// rather than dropped: the gateway can add a rung before this client ships,
/// and hiding a model the customer is paying for is worse than showing one
/// without marketing copy. The known non-chat endpoints above are the one
/// exclusion.
List<String> _entitledAliases(ZainoGatewayUsage usage) {
  final served =
      <String>{for (final alias in usage.models) alias.trim().toLowerCase()}
          .where(
            (alias) =>
                alias.isNotEmpty && !kZainoNonChatAliases.contains(alias),
          )
          .toSet();
  final ordered = <String>[
    for (final alias in kZainoTierAliases)
      if (served.contains(alias)) alias,
    for (final alias in served)
      if (!kZainoTierAliases.contains(alias)) alias,
  ];
  return ordered;
}

/// The display name for an alias, honoring the profile prefix.
///
/// Used where the registry's display name is not available (notifications,
/// share sheets, the app-switcher title).
String zainoGatewayModelDisplayName(String alias) =>
    '$kZainoGatewayProfileName.${zainoAliasMeta(alias).label}';

/// A profile with the account's key removed, for anywhere a profile might be
/// logged or shown. Never persist the result.
DirectConnectionProfile zainoGatewayProfileWithoutSecrets(
  DirectConnectionProfile profile,
) => profile.withoutSecrets();
