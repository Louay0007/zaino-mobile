<h1 align="center">Zaino AI</h1>

<p align="center">
  <img
    src="assets/icons/icon.png"
    alt="Zaino AI icon"
    width="128"
    height="128"
  />
</p>

<p align="center">
  <strong>A native mobile client for the Zaino Gateway — the LLM gateway at api.zaino-ai.com.</strong>
</p>

<p align="center">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL%203.0-16A34A" />
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.47%2B-02569B?logo=flutter" />
  <img alt="Platforms" src="https://img.shields.io/badge/Platforms-iOS%2016%2B%20%7C%20Android%207.0%2B-111827" />
</p>

<p align="center">
  <a href="#what-it-is">What it is</a> ·
  <a href="#what-you-get">Features</a> ·
  <a href="#getting-started">Getting Started</a> ·
  <a href="#api-and-endpoints">API</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="docs/BUILDING.md">Build from Source</a>
</p>

<br>

## What it is

Zaino AI is a Flutter app for iOS and Android that talks to **the Zaino
Gateway** — an OpenAI-compatible LLM gateway at `https://api.zaino-ai.com/v1`.
It is not a browser wrapper around a web UI: chat, streaming, attachments,
markdown and math rendering, and the model picker are native Flutter surfaces.

The app has **one backend**. You sign in once and it is ready — there is no
server URL to type, no key to paste, and no connection chooser. On first launch
the app opens a device-code sign-in: it mints a key inside an authenticated
browser session on the portal, then stores that key in Keychain on iOS or
Keystore on Android.

```text
                    ┌──────────────────────────┐
   Zaino AI  ──────▶│  api.zaino-ai.com/v1     │  chat completions (OpenAI wire format)
   (this repo)      │  Zaino Gateway           │  models, usage
                    └──────────────────────────┘
                            ▲
                            │ device code → key
                    ┌───────┴──────────────────┐
                    │  zaino-ai.com            │  sign-in page, plan, quota
                    │  Zaino portal            │
                    └──────────────────────────┘
```

The gateway exposes **four model aliases** rather than upstream model names, so
an operator can swap what is behind an alias without shipping a client:

| Alias | What it is | Ordering |
| --- | --- | --- |
| `fast` | Quick answers, cheapest per token | Rung 1 |
| `smart` | Balanced — the default | Rung 2 |
| `frontier` | Hardest problems, slowest, most expensive | Rung 3 |
| `fable` | Longest-horizon tier — whole-task runs and multi-step agents | Rung 4 |

The app renders the label a customer is promised (`Fast`, `Smart`, `Frontier`,
`Fable`) and never a wire value from upstream. Which aliases you can pick is
decided by your plan, read from the gateway on sign-in: an account without a
live subscription is told so, rather than handed a key that fails.

## What you get

### Chat that survives mobile

Token-by-token streaming over WebSocket. The transcript holds its place while a
response grows, pinned prompts stay put, and long conversations load without
stalling the UI. Search across conversations, organize with folders, pin what
matters, or start a temporary chat that leaves nothing behind.

### Rendering that holds up on a phone

- syntax-highlighted code blocks with copy and preview
- Mermaid diagrams rendered natively — the parser and painter are Dart, not a
  WebView ([`third_party/mermaid`](third_party/mermaid))
- LaTeX and math
- expandable reasoning, tool-call, and code-execution sections
- inline citations, source cards, and follow-up suggestions
- Chart.js embeds, sandboxed in a WebView

### Voice

Voice input with on-device or server speech recognition, plus a full voice-call
mode. Voice activity detection runs through a patched Silero model vendored in
[`third_party/vad`](third_party/vad), so the microphone stream stays owned by
the app instead of a plugin's internal recorder.

### Home screen and sharing

Widgets on iOS and Android for new chat, mic, camera, photos, and clipboard; app
quick actions; iOS App Intents and Shortcuts. The share sheet ingests text and
images from other apps straight into a prompt.

### Everything else

| Area | What's included |
| --- | --- |
| Files and media | Uploads, multimodal prompts, clipboard image paste, audio attachments |
| Notes | Autosave, pinning, AI-generated titles, AI enhancement, audio recording |
| Personalization | Light, dark, and system themes; five accent palettes; adaptive Material and Cupertino UI; haptics |
| Settings | Appearance, chat, audio, personalization, notifications, data controls |
| Languages | 14 locales: English, German, Spanish, French, Italian, Japanese, Korean, Dutch, Russian, Simplified and Traditional Chinese, Czech, Slovak, Polish |

The app's own code carries the screens for the wider Open WebUI feature set —
channels, workspace, terminal, and non-gateway providers. **In this build they
are not offered during onboarding**: the Gateway is the only backend the app
signs in to, and the old connection chooser forwards straight to gateway
sign-in. That code is kept for the platform it will serve, not as a promise that
this build exposes it.

## API and endpoints

Two URLs, because the split is real:

| Purpose | Base URL |
| --- | --- |
| Inference (OpenAI-compatible) | `https://api.zaino-ai.com/v1` |
| Sign-in, quota, plan | `https://zaino-ai.com` |

Both are constants in
[`zaino_gateway_models.dart`](packages/zaino_core/lib/features/zaino_gateway/models/zaino_gateway_models.dart),
overridable per `ZainoGatewayEndpoint` so a self-hosted deployment works without
a separate build.

The gateway speaks the OpenAI wire format on `/v1/chat/completions`. Requests go
out with the `zn-` key minted at sign-in. The device flow is RFC 8628 style:

| Step | Endpoint | Notes |
| --- | --- | --- |
| Issue a code | `POST /api/auth/device` | Returns `user_code`, `device_code`, `expires_in`, `interval` |
| Approve | `https://zaino-ai.com/device?user_code=…` | Opened in the system browser |
| Poll for the key | `POST /api/auth/device/token` | `authorization_pending`, `slow_down`, `expired_token`, `access_denied` |
| Read quota | `GET /api/device/usage` | Plan and per-alias allowance |

Codes live 15 minutes and poll every 5. A `slow_down` answer must be respected,
and the app does.

## Getting started

### Install

Build from source — see **[docs/BUILDING.md](docs/BUILDING.md)**.

```bash
git clone https://github.com/Louay0007/zaino-mobile.git
cd zaino-mobile
flutter pub get
dart run build_runner build
flutter run -d ios   # or: flutter run -d android
```

Codegen is not optional: Riverpod providers, Freezed models, JSON
serialization, Drift tables and Pigeon bindings generate into git-ignored
`*.g.dart` / `*.freezed.dart` files. A fresh clone has none of them.

### Use

1. Launch the app. It opens the gateway sign-in screen.
2. Copy the short code it shows, or tap through to the sign-in page.
3. Approve the code in your browser. The app finishes on its own.
4. Pick an alias — `Fast`, `Smart`, or `Frontier` — and start chatting.

## Retained code

The tree still contains the Open WebUI, Direct and Hermes transports it grew
from: the server connection screen, reverse-proxy cookie handling, JWT and LDAP
sign-in, Ollama and OpenAI-compatible adapters, and the Hermes agent client.
`route_redirect.dart` makes the gateway the only reachable entry point, so none
of it is offered by this build. It is kept because the packages under
[`packages/`](packages) are shared and because removing a working transport is a
one-way door — not because a user of this app can reach it.

The rule when touching it: a backend the app cannot sign in to must not appear
in onboarding, and adding a second one is a product decision made there, not a
side effect of a settings screen.

## Privacy

- Chats, notes, and drafts are stored on your device.
- Credentials use platform secure storage: Keychain on iOS, Keystore on
  Android.
- No third-party analytics or advertising SDKs.
- Diagnostic logging is local and transient.
- No developer-operated backend relays your data. Traffic goes from your device
  to the gateway you signed in to, and nowhere else.

Full details in [PRIVACY_POLICY.md](PRIVACY_POLICY.md).

## Project layout

```text
lib/
  core/                 auth, routing, models, networking, platform services
  features/
    zaino_gateway/      gateway sign-in, account, quota
    chat/               conversations, attachments, streaming, voice call
    notes/              note editor and AI-assisted note workflows
    navigation/         chat shell, drawer, adaptive navigation
    profile/            theme, preferences, app customization
  l10n/                 ARB translation sources
  platform/             Pigeon bindings to iOS and Android
  shared/               reusable widgets, theme tokens
packages/
  zaino_core/           Flutter-free core: gateway client, storage, routing policy
  zaino_markdown/       markdown pipeline
  zaino_theme/          design tokens
  zaino_ddgs/           on-device web search
third_party/
  mermaid/              native Mermaid parser and painter (MIT)
  katex/                KaTeX port for math (MIT)
  vad/                  patched Silero VAD 0.0.8 (MIT)
```

## Contributing

- Bugs → [GitHub Issues](https://github.com/Louay0007/zaino-mobile/issues)
- Features, deployment notes, questions →
  [GitHub Discussions](https://github.com/Louay0007/zaino-mobile/discussions)

Unsolicited pull requests are not the primary contribution path right now. Open
an issue or discussion first so changes line up with the roadmap.

Before handing work off, `flutter analyze` and `dart run tool/run_test_shards.dart`
are the local gates. CI runs both on pushes to `main` and on pull requests.

## Acknowledgements

Zaino AI is derived from **[Conduit](https://github.com/cogwheel0/conduit)**, a
native Flutter client for Open WebUI and other backends by Tunap Paul, used
under the GPL-3.0. See [NOTICE.md](NOTICE.md) for what changed.

It also vendors:

- [mermaid](https://github.com/orestesgaolin/mermaid) — native Mermaid rendering (MIT)
- [katex](https://github.com/orestesgaolin/katex) — KaTeX math rendering (MIT)
- [vad](https://github.com/keyur2maru/vad) — Silero voice activity detection (MIT)

## License

Released under the [GPL-3.0 License](LICENSE).

Zaino AI is an independent client and is not affiliated with Open WebUI.
