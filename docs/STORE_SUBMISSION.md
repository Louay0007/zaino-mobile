# Store submission checklist — Zaino AI

Code-side items are verified in the tree. Console-side items below cannot be
done from the repo and block submission until completed in App Store Connect /
Play Console.

## Already verified in code

- No `NSAllowsArbitraryLoads`; only `NSAllowsLocalNetworking`
  (`ios/Runner/Info.plist`).
- `ios/Runner/PrivacyInfo.xcprivacy` present, referenced in the Runner
  target, covers UserDefaults (CA92.1/1C8F.1), system boot time (35F9.1),
  file timestamps (C617.1), disk space (E174.1), and the collected data
  types the stores ask about.
- `ITSAppUsesNonExemptEncryption = false` set.
- Location: When-In-Use only on iOS; Android `ACCESS_FINE_LOCATION` removed,
  coarse only.
- In-app account deletion: Settings → Zaino Gateway → Delete account
  (two-step confirmation, incl. the "deletion does not cancel a
  subscription" note) → `DELETE /api/device/account` on the portal, then
  local wipe. Web page: https://zaino-ai.com/account/delete (live).
- Report flow: flag action on each completed assistant message posts to the
  portal feedback surface (`comment: 'REPORT'`, rating preserved).
- Support contact: `support@zaino-ai.com` row in About (native + Flutter).
- No purchase UI or purchase links in the app (the "Manage subscription"
  row was removed; API-keys row kept for account management). This is the
  no-IAP path for v1.
- First-run AI disclosure: sign-in footnote states messages go to the
  Zaino Gateway and the model provider serving the selected tier.
- Android `targetSdkVersion = 36` (Flutter default in
  `FlutterExtension.kt`), `compileSdk = 37`.
- pubspec description, `PRIVACY_POLICY.md`, and `docs/BUILDING.md` describe
  the gateway-only product.
- Live E2E (`test_driver/store_e2e_test.dart`): signed-in chat sends a
  message from the real UI; portal mirror verified server-side.

## App Review notes (paste into App Store Connect)

> Zaino AI is a native Flutter client for the Zaino Gateway. Chat,
> streaming, markdown/math rendering, and the model picker are native
> surfaces — there is no WebView wrapper; the only WebView renders sandboxed
> Chart.js blocks. Sign-in uses an RFC 8628 device-code flow against the
> user's own Zaino account; no purchase occurs in the app. Account deletion
> is available in Settings → Zaino Gateway → Delete account and at
> https://zaino-ai.com/account/delete. A test account is provided below [add
> dedicated review-account credentials here at submission time — do not
> commit them to the repo].

## Play Console — still to do in the console

- **Permissions declaration form** for `FOREGROUND_SERVICE_PHONE_CALL`.
  Justification: the voice-call mode uses flutter_callkit_incoming, whose
  `CallkitNotificationService` hardcodes
  `FOREGROUND_SERVICE_TYPE_PHONE_CALL` in `startForeground` (plugin
  `CallkitNotificationService.kt`). Removing the permission/type crashes
  the call service on Android 14+. Declare it as required for the in-app
  voice-call feature; do not claim telephony use.
- **Data safety form** matching `PrivacyInfo.xcprivacy`:
  messages/other in-app content (collected + shared to gateway/model
  provider, app functionality), audio (voice input; shared only if server
  STT selected), photos/videos (attachments), approximate location
  (opt-in), email address (account management), device/other IDs (the
  `zn-` key), diagnostics (local only). Declare "data encrypted in
  transit" and "users can request data deletion" (in-app + web URL above).
- **AI-generated content declaration**: yes — text-to-text AI chatbot is
  the central feature; report flow is the user-feedback mechanism.
- **Account deletion URL**: enter https://zaino-ai.com/account/delete.
- **Content rating / age**: AI chatbot with unrestricted output — answer
  so it lands at 17+ territory; declare user-generated content and
  unrestricted web access.
- **Sensitive permissions**: complete the microphone/camera declarations.
- **Closed testing**: if the Play account is a personal account created
  after 2023-11-13, run 12 testers for 14 days before production access.
- Verify the uploaded AAB badging shows `targetSdkVersion >= 36` (no
  Android SDK on the dev host used for this audit; source default is 36).

## App Store Connect — still to do in the console

- Age rating questionnaire: unrestricted AI output (17+ / 18+ tier),
  UGC = yes, unrestricted web access = yes.
- Privacy nutrition labels matching `PrivacyInfo.xcprivacy`.
- Screenshots from the real app in use; no device-frame-only mockups.
  Keep upstream model vendor names out of the description and screenshots.
- Review notes as above, with a dedicated test account (credentials in
  the notes field only).
