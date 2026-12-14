# Zaino AI Privacy Policy

Effective date: 2026-12-14

Zaino AI is a native mobile client for the **Zaino Gateway**, an
OpenAI-compatible AI service operated by Zaino AI at `api.zaino-ai.com`. This
policy describes what the app collects, where it goes, and how to delete it.

**This build signs in to one backend: the Zaino Gateway.** Earlier versions of
this app could connect to a self-hosted Open WebUI server, an Ollama endpoint,
or a Hermes server. That code is still in the repository, but it is not
reachable from onboarding or settings in this build, and this policy describes
only what this build does.

## Who we are

Zaino AI operates the gateway your messages are sent to. That makes us a data
controller for the content you send through the app, not merely a client
passing data to someone else's server.

- Gateway (inference): `https://api.zaino-ai.com/v1`
- Portal (sign-in, plan, quota, deletion): `https://zaino-ai.com`

## Information we collect

**You give us:**

- **Account details** — the email address and organization name on your Zaino
  account, and an optional profile picture.
- **Your messages** — the prompts you write, the model's replies, and any
  reasoning or tool output shown in a conversation.
- **Attachments** — files, images, and audio you choose to attach to a prompt.
- **Voice input** — audio captured when you use dictation or a voice call.
- **Location** — approximate location, only if you turn the location feature on
  and grant permission.
- **Memories, projects, and custom instructions** — text you save so the model
  can use it in later conversations.
- **Scheduled prompts** — prompts you ask the app to run on a recurring basis.

**We generate:**

- **Usage records** — which model alias served a request, token counts, and
  cost. These are the billing record. They contain no message content.
- **A device key** — a `zn-` credential minted when you sign in, stored in the
  iOS Keychain or Android Keystore on your device.

**We do not collect:**

- Advertising identifiers, and we do not track you across apps or websites.
- Your contacts, calendar, or health data.
- Precise GPS location.
- Analytics or crash-reporting telemetry. The app has no third-party analytics
  or advertising SDKs.

## How we use it

- **Serve your requests.** Your prompt is sent to the gateway, which forwards
  it to the model provider serving the tier you selected, and returns the
  reply.
- **Meter your plan.** Token counts are recorded so your allowance can be
  counted and your usage reported to you.
- **Keep your account working.** Sign-in, quota, and plan state.
- **Sync your chats.** Conversations started on the web portal appear in the
  app, and conversations started in the app appear on the web portal.
- **Improve reliability.** Local, transient error logs used to show you what
  went wrong.

We do not sell your data, and we do not use your messages to train models.

## Where your data goes

| What | Where it goes | Why |
| --- | --- | --- |
| Prompts, replies, attachments | `api.zaino-ai.com`, then the model provider serving your tier | To answer you |
| Account email, plan, quota | `zaino-ai.com` | Sign-in and billing |
| Chat history | `zaino-ai.com` (portal) and your device | Cross-device sync |
| Voice audio | Your device, or the gateway if you choose server speech recognition | Transcription |
| Approximate location | The gateway, only when you enable it | Location-aware prompts |
| Web search queries | A public search engine, from your device | On-device web search |

**Model providers.** The gateway routes each request to whichever upstream
model serves the tier you picked (`Fast`, `Smart`, `Frontier`, `Fable`). Those
providers process your prompt under their own terms. We do not disclose which
upstream model sits behind a tier, because that changes without notice.

**On-device web search.** When you enable web search for a model that has none
of its own, the app searches from your device. Queries the model writes go
directly to a public search engine — DuckDuckGo by default, then Brave, Bing,
Mojeek, or Wikipedia if it does not answer, or only the engine you choose in
settings. When the model opens a result, or a link you wrote, that page is
downloaded directly from your device. These requests carry your device's IP
address and your chosen region and safe-search setting. They do not pass
through the gateway.

**Apple On-Device.** When you select Apple On-Device, inference runs locally
through Apple's Foundation Models framework. Prompt and response content is not
sent to the gateway for that request. Chat-history sync remains a separate
setting.

**Apple Private Cloud Compute.** When you select Apple PCC, the conversation
content and any images needed for that request are sent to Apple's Private
Cloud Compute service. Zaino AI does not operate an intermediary server for
that request. If you enable on-device fallback, a PCC network failure may be
retried with Apple's on-device model. Apple's processing and retention terms
apply.

## Chat history on your device

Conversations are stored in a local database on your device. By default they
are also synced to your Zaino account so the web portal and the app show the
same history. You can keep history on this device only; changing that setting
applies to new chats and does not upload existing on-device chats.

Temporary chats are excluded from sync and from memory extraction, and are
deleted automatically.

## Permissions

The app asks only for what a feature you chose needs:

- **Microphone** — voice messages, dictation, and voice calls.
- **Speech recognition** — transcribing your voice to text.
- **Camera** — taking a photo to attach to a message.
- **Photos** — picking an existing image or video to attach.
- **Location (while in use)** — attaching approximate location to a prompt,
  only when you enable it.
- **Local network** — connecting to AI servers running on your own network.
- **Notifications** — telling you when a scheduled prompt has run.

You can decline any of these. The features that need them will not work, and
nothing else changes.

## Security

- Your `zn-` key is stored in the iOS Keychain or Android Keystore, never in a
  plain preferences file.
- All traffic to the gateway and portal uses HTTPS.
- The app does not log your key, your prompts, or your message content.
- No system is perfectly secure. Protect access to your device.

## Data retention

- **On your device** — conversations, notes, and preferences stay until you
  delete them, clear app data, or uninstall.
- **On the gateway** — your chats, memories, projects, and scheduled prompts
  stay until you delete them or delete your account.
- **Billing records** — token counts, amounts, and invoice history are retained
  after account deletion because tax and accounting rules require them. They
  contain no message content.

## Deleting your account and your data

You can delete your account and its data at any time:

- **In the app** — Settings → Zaino Gateway → **Delete account**.
- **On the web** — <https://zaino-ai.com/account/delete>.

Deleting your account removes your chats, messages, memories, projects,
scheduled prompts, attachments, share links, and API keys. It takes effect
immediately. Billing records are retained as described above.

**Deleting your account does not cancel a subscription bought through the App
Store or Google Play.** Cancel it in the store first, or billing continues.

If you cannot sign in, email <support@zaino-ai.com> from the address on the
account and we will delete it for you.

## Your choices

- Delete individual conversations, memories, projects, or scheduled prompts.
- Keep chat history on this device only.
- Turn web search off, or choose which search engine it uses.
- Revoke a device's access by signing out, which deletes its key.
- Delete your account entirely, as above.

Depending on where you live, you may also have the right to access, correct,
export, or object to our processing of your data. Contact us to exercise those
rights.

## Children's privacy

Zaino AI is not directed to children under 13, or under the minimum age
required in your jurisdiction. Do not use the app if you do not meet the
applicable age requirement.

## Changes to this policy

We may update this policy to reflect changes to the app or to legal
requirements. Material changes will be reflected in the app bundle and in the
release notes.

## Contact

Questions about this policy, or requests about your data:
<support@zaino-ai.com>


