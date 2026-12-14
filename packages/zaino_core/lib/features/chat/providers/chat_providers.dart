/// Providers for the chat feature: the message transcript, the turn
/// pipelines for all three backends, and the conversation mutations.
///
/// This file is the library root and holds nothing but its imports and its
/// `part` directives. The implementation lives in the parts, which are split
/// by domain rather than by layer -- a turn pipeline touches state, storage
/// and transport together, so cutting it any other way would just scatter it.
///
/// They are `part` files rather than separate libraries on purpose. The code
/// leans hard on library-private helpers across every seam (the `ref` readers
/// in `chat_context_readers.dart` are reached from all of them), so making it
/// libraries would mean promoting that scaffolding to public API. Parts keep
/// privacy intact and keep every importer's path unchanged.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clock/clock.dart' show clock;
import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/drift.dart' show Value;
import 'package:meta/meta.dart';
import 'package:zaino_core/utils/openwebui_request_variables.dart';
import 'package:zaino_core/ports/app_lifecycle.dart';
import 'package:zaino_core/ports/wakelock_port.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import 'package:zaino_core/auth/api_auth_interceptor.dart';
import 'package:zaino_core/auth/openwebui_account_owner_marker.dart';

import 'package:zaino_core/models/backend_config.dart';
import 'package:zaino_core/models/chat_comparison.dart';
import 'package:zaino_core/models/chat_message.dart';
import 'package:zaino_core/models/message_voice.dart';
import 'package:zaino_core/models/model.dart';
import 'package:zaino_core/models/openwebui_chat_prompt.dart';
import 'package:zaino_core/models/openwebui_chat_settings.dart';
import 'package:zaino_core/models/conversation.dart';
import 'package:zaino_core/models/file_info.dart';
import 'package:zaino_core/models/folder.dart'
    show Folder, FolderProjectDefaults;
import 'package:zaino_core/models/server_config.dart';
import 'package:zaino_core/models/user.dart' show User;

import 'package:zaino_core/database/account_storage_isolation.dart';
// Re-exported because it used to live in this library and a dozen callers
// still reach it through here. An imported symbol is not re-exported, so
// moving it to the core without this turns every one of those into an error.
export 'package:zaino_core/database/account_storage_isolation.dart'
    show conversationUsesOpenWebUiStorage;
import 'package:zaino_core/database/app_database.dart';
import 'package:zaino_core/database/daos/outbox_dao.dart';
import 'package:zaino_core/database/database_manager.dart';

import 'package:zaino_core/database/database_provider.dart';

import 'package:zaino_core/database/chat_database_repository.dart';

import 'package:zaino_core/database/local_conversation_loader.dart';

import 'package:zaino_core/database/mappers/chat_blob_mapper.dart';
import 'package:zaino_core/database/mappers/conversation_assembler.dart';
import 'package:zaino_core/database/models/chat_transcript_window.dart';

import 'package:zaino_core/providers/host_ports.dart';

import 'package:zaino_core/providers/app_providers.dart';
import 'package:zaino_core/sync/chat_locks.dart';

import 'package:zaino_core/sync/clock.dart';

import 'package:zaino_core/sync/id_remapper.dart';

import 'package:zaino_core/sync/outbox_drainer.dart'
    show OutboxDeferralException;
import 'package:zaino_core/sync/pull_sync.dart' show parseChatRowsWorker;
import 'package:zaino_core/sync/sync_engine.dart';
import 'package:zaino_core/sync/sync_api_client.dart'
    show SyncTerminalException;

import 'package:zaino_core/services/chat_completion_transport.dart';

import 'package:zaino_core/services/api_service.dart';
import 'package:zaino_core/services/moa_completion.dart';
import 'package:zaino_core/services/openwebui_stream_parser.dart';

import 'package:zaino_core/services/connectivity_service.dart'
    show isOnlineProvider;
import 'package:zaino_core/services/location_service.dart';

import 'package:zaino_core/services/settings_service.dart';
import 'package:zaino_core/services/socket_service.dart';
import 'package:zaino_core/services/streaming_response_controller.dart';

import 'package:zaino_core/services/streaming_helper.dart';
import 'package:zaino_core/services/openwebui_outlet.dart';

import 'package:zaino_core/services/performance_profiler.dart';

import 'package:zaino_core/services/conversation_parsing.dart';

import 'package:zaino_core/services/worker_manager.dart';
import 'package:zaino_core/utils/debug_logger.dart';

import 'package:zaino_core/utils/json_normalization.dart';
import 'package:zaino_core/utils/foundation_compat.dart';

import 'package:zaino_core/utils/message_tree_utils.dart' as message_tree;

import 'package:zaino_core/utils/openwebui_message_payload.dart';
import 'package:zaino_core/utils/persisted_message_content.dart';

import 'package:zaino_markdown/zaino_markdown.dart';

import 'package:zaino_core/features/auth/providers/unified_auth_providers.dart';

import 'package:zaino_core/features/chat/utils/follow_ups_socket_event.dart';

import 'package:zaino_core/features/hermes/models/hermes_chat_input.dart';
import 'package:zaino_core/features/hermes/models/hermes_capabilities.dart';
import 'package:zaino_core/features/hermes/models/hermes_config.dart';
import 'package:zaino_core/features/hermes/models/hermes_connection_profile.dart';
import 'package:zaino_core/features/hermes/models/hermes_model.dart';

import 'package:zaino_core/features/hermes/controllers/hermes_busy_turn_controller.dart';

import 'package:zaino_core/features/hermes/providers/hermes_providers.dart';
import 'package:zaino_core/features/hermes/services/hermes_api_service.dart';
import 'package:zaino_core/features/hermes/services/hermes_backend_service.dart';
import 'package:zaino_core/features/hermes/services/hermes_local_document_service.dart';
import 'package:zaino_core/features/hermes/services/hermes_local_document_trust_store.dart';
import 'package:zaino_core/features/hermes/services/hermes_message_mapper.dart';
import 'package:zaino_core/features/hermes/services/hermes_run_transport.dart';
import 'package:zaino_core/features/hermes/services/hermes_session_provenance.dart';
import 'package:zaino_core/features/direct_connections/direct_connections.dart';
import 'package:zaino_core/features/zaino_gateway/providers/zaino_gateway_providers.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_chat_sync.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_profiles.dart';
import 'package:zaino_core/features/zaino_gateway/services/zaino_gateway_client.dart';
import 'package:zaino_core/features/direct_connections/providers/direct_mcp_providers.dart';
import 'package:zaino_core/features/direct_connections/models/direct_mcp_server.dart';
import 'package:zaino_core/features/direct_connections/services/direct_mcp_client.dart';

import 'package:zaino_core/features/chat/models/chat_context_attachment.dart';
import 'package:zaino_core/features/chat/providers/context_attachments_provider.dart';
import 'package:zaino_core/features/chat/providers/reasoning_effort_provider.dart';

import 'package:zaino_core/features/tools/providers/tools_providers.dart';
import 'package:zaino_core/features/integrations/personal_tool_execution.dart';
import 'package:zaino_core/features/integrations/personal_connection_client.dart';
import 'package:zaino_core/features/integrations/personal_connection_settings.dart';
import 'package:zaino_core/features/integrations/providers/personal_connections_providers.dart'
    show
        PersonalConnectionsAccess,
        PersonalConnectionsBlock,
        personalConnectionsAccessProvider,
        personalSelectionNoticeProvider;
import 'package:zaino_core/utils/system_prompt.dart';
import 'package:zaino_core/features/direct_connections/services/direct_chat_storage.dart';
import 'package:zaino_core/features/web_search/web_search.dart';

import '../services/chat_transport_dispatch.dart';

import 'package:zaino_core/features/chat/services/chat_backup.dart'
    show ChatImportPreview, prepareChatImport;
import 'package:zaino_core/features/chat/services/chat_branch_service.dart';
import 'package:zaino_core/features/chat/services/chat_data_controls.dart';
import 'package:zaino_core/features/chat/services/chat_comparison_service.dart';
import 'package:zaino_core/features/chat/services/chat_history_reader.dart';
import 'package:zaino_core/features/chat/providers/attached_files_provider.dart';
import 'package:zaino_core/features/chat/services/reviewer_mode_service.dart';

part 'chat_attachments.dart';
part 'chat_branch_controller.dart';
part 'chat_capability_providers.dart';
part 'chat_comparison_controller.dart';
part 'chat_composer_providers.dart';
part 'chat_context_readers.dart';
part 'chat_conversation_mutations.dart';
part 'chat_data_controls_controller.dart';
part 'chat_direct_routing.dart';
part 'chat_direct_turns.dart';
part 'chat_feature_defaults.dart';
part 'chat_generation_control.dart';
part 'chat_headless_completion.dart';
part 'chat_hermes_projection_store.dart';
part 'chat_hermes_replay.dart';
part 'chat_hermes_turns.dart';
part 'chat_message_structure.dart';
part 'chat_messages_notifier.dart';
part 'chat_mutation_ownership.dart';
part 'chat_openapi_tools.dart';
part 'chat_openwebui_requests.dart';
part 'chat_openwebui_settings.dart';
part 'chat_regeneration.dart';
part 'chat_send_message.dart';
part 'chat_send_placeholder.dart';
part 'chat_session_lifecycle.dart';
part 'chat_streaming_content.dart';
part 'chat_transcript_paging.dart';
part 'chat_voice_chat_metadata.dart';
part 'chat_providers.g.dart';
