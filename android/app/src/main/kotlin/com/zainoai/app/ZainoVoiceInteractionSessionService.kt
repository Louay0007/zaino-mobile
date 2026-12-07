package com.zainoai.app

import android.service.voice.VoiceInteractionService

/**
 * The service Android binds while Zaino is the default digital assistant.
 * Its sessions come from [ZainoAssistSessionService].
 *
 * The name is historical: this class used to be the session service, and
 * Android remembers the chosen assistant by this class name, so renaming it
 * would unset Zaino as the assistant when the app updates.
 */
class ZainoVoiceInteractionSessionService : VoiceInteractionService()
