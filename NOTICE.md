# Notice

Zaino AI is a modified version of **Conduit** (https://github.com/cogwheel0/conduit),
a native Flutter client for Open WebUI and other backends.

    Conduit
    Copyright (C) 2026 Tunap Paul
    Licensed under the GNU General Public License v3.0

Zaino AI is distributed under the same license. The full text is in
[LICENSE](LICENSE), and the upstream copyright line is kept there unchanged, as
the GPL requires.

## What changed

This is not a cosmetic fork. The significant changes, in the order they were
made:

**Backend.** Conduit offers several connect modes — Open WebUI, Direct, and
Hermes — chosen on first launch. Zaino AI signs in to exactly one backend, the
Zaino Gateway, using an RFC 8628 device-code flow that mints a `zn-` key inside
an authenticated browser session. The connection chooser is retired: the route
survives so stale deep links do not 404, and it forwards to gateway sign-in.

**Gateway client.** New: `packages/zaino_core/lib/features/zaino_gateway/` —
device authorization, token polling with the RFC error set, quota reads, and a
profile builder that presents three model aliases (`fast`, `smart`, `frontier`)
instead of upstream model names. The gateway's session is merged into the Direct
connection list as a reserved profile so chat, attachments and streaming work
without a second transport; it is synthesized on read and never persisted.

**Branding.** App identity, package ids (`com.zainoai.app`), bundle id, icons,
splash, localization keys, and store metadata. The Shoelace-derived icon was
replaced with the Zaino mark.

**Vendored dependencies.** `third_party/mermaid` and `third_party/katex` are
vendored as plain directories rather than git submodules, so a clone builds
without `--recursive`. `third_party/vad` is a patched `vad` 0.0.8; its README
lists every change (Silero v5 frame context, a per-frame native memory leak, and
typed-list audio conversion).

**Removed.** The macOS/desktop target and its Sparkle update channel, the
LibreChat transport, and the store screenshots shipped with the upstream README
— they showed the retired connection chooser and the upstream app's name.

## Third-party code

| Component | Upstream | License |
| --- | --- | --- |
| Mermaid renderer | [orestesgaolin/mermaid](https://github.com/orestesgaolin/mermaid) | MIT |
| KaTeX port | [orestesgaolin/katex](https://github.com/orestesgaolin/katex) | MIT |
| Silero VAD bindings | [keyur2maru/vad](https://github.com/keyur2maru/vad) | MIT |

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the Open WebUI icon,
ddgs, and model logo attributions.

## Trademarks

"Zaino AI" and the Zaino mark belong to the operator of this repository.
"Open WebUI" belongs to its authors. Zaino AI is an independent client and is
not affiliated with or endorsed by the Open WebUI project.
