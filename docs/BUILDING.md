# Building Zaino AI

Everything needed to build, run, and verify Zaino AI from source. If you only
want to *use* the app, install it from the
[App Store](https://apps.apple.com/us/app/zaino-open-webui-client/id6749840287)
or [Google Play](https://play.google.com/store/apps/details?id=com.zainoai.app)
instead.

## Requirements

| | |
| --- | --- |
| Flutter SDK | Flutter `3.47.0` or newer, with Dart `3.13.0` or newer |
| Android | Java 17+, AGP 9.1.0, KGP 2.4.0, Gradle 9.3.1, Android SDK 36, Android 7.0+ (API 24) at runtime |
| iOS | Xcode with an iOS 16.0+ deployment target |
| Backend | The Zaino Gateway (`api.zaino-ai.com`) — the only backend this build signs in to. Retained Open WebUI/Ollama/Hermes transports exist in the tree but are not offered during onboarding (see README "Retained code") |

Apple On-Device requires Xcode 26 and an iOS 26 device that supports Apple
Intelligence. It uses the local SystemLanguageModel with a 4K context window;
image input, reasoning controls, and tool parameters are rejected.

Apple Private Cloud Compute additionally requires Xcode 27, an iOS 27 device
that supports Apple Intelligence, and Apple's managed PCC entitlement. The iOS
build keeps PCC compiled out on older SDKs while retaining the iOS 16 deployment
target. PCC accepts image data URLs and Direct generation parameters including
`temperature`, `max_tokens`, `top_p`, `top_k`, `seed`, and OpenAI-style
`response_format.json_schema`; tool parameters are rejected.

## Clone

```bash
git clone https://github.com/Louay0007/zaino-mobile.git
cd zaino-mobile
```

No `--recursive` and no `git submodule` step. The three path dependencies are
vendored as ordinary directories, so they arrive with the clone:

- `third_party/mermaid`: the native Mermaid renderer packages
  (`mermaid_core`, `mermaid_flutter`), referenced by path from `pubspec.yaml`.
  Without it, `flutter pub get` fails.
- `third_party/katex`: the KaTeX port for math, pulled in by `mermaid_core`.
- `third_party/vad`: a patched `vad` 0.0.8; see its `README.md` for the changes.

## Run

```bash
flutter pub get
dart run build_runner build
XCODE_XCCONFIG_FILE="$PWD/ios/Flutter/ArmOnly.xcconfig" flutter run -d ios
# or
flutter run -d android
```

`dart run build_runner build` is not optional. Riverpod providers, Freezed
models, JSON serialization, Drift tables, and Pigeon bindings all generate into
`*.g.dart` / `*.freezed.dart` files that are **git-ignored**. A fresh clone or a
new worktree has none of them, so the analyzer will report hundreds of errors
until codegen runs. If you see missing-symbol errors that look impossible, run
codegen before you start debugging.

The iOS simulator build targets Apple Silicon only. The `XCODE_XCCONFIG_FILE`
setting excludes x86_64 from Swift packages as well as the app and extensions.
Use an ARM emulator or device for Android development.

Pigeon remains pinned separately because its analyzer constraint does not
overlap the Dart 3.13-compatible Riverpod and Freezed generators. Install its
isolated tool dependencies before regenerating platform bindings:

```bash
dart pub get --directory tool/pigeon_codegen
dart tool/pigeon_codegen/bin/generate.dart
```

`vad` 0.0.8 still declares Record 6.x support. The root pubspec temporarily
pins VAD and overrides `record` to 7.1.1; Zaino AI passes VAD a PCM stream owned
by `VoiceInputService`, so VAD never creates its incompatible internal
recorder. Remove the override and exact VAD pin when [upstream issue
#22](https://github.com/keyur2maru/vad/issues/22) ships Record 7 support. Keep
the Zaino AI-owned stream until upstream can also preserve externally managed
iOS audio sessions.

## Verify

```bash
flutter pub get
dart run build_runner build
flutter analyze
dart run tool/run_test_shards.dart
```

`flutter analyze` and the test suite are the local gates before handing work
off. `tool/run_test_shards.dart` runs every test file through a few combined
entrypoints, which is much faster than plain `flutter test`; use
`flutter test <file>` for a single file. CI (`.github/workflows/ci.yml`) runs
the analyzer and this test runner on pushes to `main` and on pull requests.

Tests use `flutter_test` with `package:checks` for assertions and `mocktail` for
mocks. Lints come from `flutter_lints` plus `riverpod_lint`.

## Release builds

```bash
# Android
flutter build apk --target-platform android-arm,android-arm64 --release
flutter build appbundle --target-platform android-arm,android-arm64 --release

# iOS
XCODE_XCCONFIG_FILE="$PWD/ios/Flutter/ArmOnly.xcconfig" flutter build ios --release
```

`scripts/release.sh` drives the tagged release flow used by the maintainer.

## Localization

Translations live in `lib/l10n/*.arb`, configured by `l10n.yaml`. English
(`app_en.arb`) is the template; every other locale mirrors its keys.

Do not hand-edit the generated localization Dart. Edit the ARB inputs and let
codegen regenerate. Two helpers validate the result, and CI runs the same
checks:

```bash
dart run tool/validate_arb_locales.dart
dart run tool/verify_arb_descriptions.dart
```

Every key in `app_en.arb` needs an `@key` entry with a `description`, and that
description is the only context a translator gets.

## Project layout

```text
lib/
  core/                 auth, routing, models, networking, database, platform services
    auth/               token storage, interceptors, cookie + proxy handling
    database/           Drift schema, DAOs, mappers, full-text search
    services/           API client, streaming, widgets, quick actions
  features/
    auth/               server setup, login, SSO, proxy auth
    channels/           channel browsing and threaded messaging
    chat/               conversations, attachments, tools, streaming, voice call
    direct_connections/ OpenAI-compatible, Ollama, and OpenRouter profiles
    hermes/             Hermes Agent transport, approvals, scheduled jobs
    navigation/         chat shell, drawer, adaptive navigation
    notes/              note editor and AI-assisted note workflows
    notifications/      notification routing and gating
    profile/            theme, preferences, app customization
    prompts/            prompt helpers and prompt variable UI
    terminal/           WebSocket terminal sessions and file browser
    tools/              tool integration surfaces
    workspace/          native models, knowledge, prompts, tools, skills
  l10n/                 ARB translation sources
  shared/               reusable widgets, theme tokens, task infrastructure
```

## Conventions

- Diagnostics go through `DebugLogger` (`lib/core/utils/debug_logger.dart`) with
  slash-scoped `scope:` values like `auth/proxy`, `streaming/helper`, or
  `models/default`. No raw `print` calls.
- Credentials and auth tokens belong in `flutter_secure_storage` via
  `SecureCredentialStorage`. Auth-bearing headers stay scoped to Dio clients
  configured for the selected `ServerConfig.url`.
- `lib/core/services/api_service.dart` is roughly 6000 lines and mixes many
  endpoint families. Before changing a call, confirm the endpoint against the
  server it targets; the Open WebUI reference checkout this used to point at
  is not vendored.
- Chat markdown is sanitized in `lib/features/chat/views/chat_page.dart`, but
  Chart.js blocks still render through a WebView in
  `lib/shared/widgets/markdown/markdown_config.dart`. Treat model output as
  untrusted when touching that pipeline.

## Platform permissions

**Android** requests microphone, camera, and optional location access for voice
input, image capture, and location sharing. Attachments go through the system
photo picker, so no broad storage permission is needed.

**iOS** requests microphone, speech recognition, camera, photo library, and
optional location-when-in-use access for the same workflows.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `flutter pub get` cannot resolve `mermaid_core` | `third_party/mermaid` is missing; re-clone, it is vendored in the repo. |
| Analyzer reports errors in files you never touched | Generated code is missing. Run `dart run build_runner build`. |
| Codegen fails with output conflicts | `dart run build_runner build --delete-conflicting-outputs` |
| iOS device build fails | `cd ios && pod install`, then confirm signing in Xcode. |
| Android build fails | Check the Java 17 / Gradle toolchain, then `flutter clean`. |
| Streaming stalls against your server | Confirm `ENABLE_WEBSOCKET_SUPPORT="true"` on the Open WebUI deployment. |
