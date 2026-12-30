import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/database/app_database.dart';
import '../../data/assistant_orchestrator.dart';
import '../../data/assistant_settings_repository.dart';
import 'assistant_event_state.dart';

class AssistantBloc extends Bloc<AssistantEvent, AssistantState> {
  final AppDatabase _db;
  final AssistantSettingsRepository _settings;
  final AssistantOrchestrator _orchestrator;
  StreamSubscription<List<ChatMessage>>? _sub;

  AssistantBloc(this._db, this._settings, this._orchestrator)
    : super(const AssistantState()) {
    on<AssistantStarted>(_onStarted);
    on<AssistantConfigReloaded>(_onConfigReloaded);
    on<_AssistantMessagesUpdated>(_onMessagesUpdated);
    on<_AssistantLoadFailed>(_onLoadFailed);
    on<_AssistantStatusChanged>(_onStatusChanged);
    on<AssistantMessageSent>(_onMessageSent);
    on<AssistantActionConfirmed>(_onActionConfirmed);
    on<AssistantChatCleared>(_onChatCleared);
  }

  Future<void> _onStarted(
    AssistantStarted event,
    Emitter<AssistantState> emit,
  ) async {
    emit(state.copyWith(loading: true, clearError: true));
    final config = await _settings.loadConfig();
    emit(state.copyWith(config: config));
    await _sub?.cancel();
    _sub = _db.watchChatMessages().listen(
      (messages) => add(_AssistantMessagesUpdated(messages)),
      onError: (Object error, StackTrace stackTrace) {
        addError(error, stackTrace);
        add(const _AssistantLoadFailed());
      },
    );
  }

  Future<void> _onConfigReloaded(
    AssistantConfigReloaded event,
    Emitter<AssistantState> emit,
  ) async {
    final config = await _settings.loadConfig();
    emit(state.copyWith(config: config));
  }

  void _onMessagesUpdated(
    _AssistantMessagesUpdated event,
    Emitter<AssistantState> emit,
  ) {
    emit(
      state.copyWith(
        messages: event.messages,
        loading: false,
        clearError: true,
      ),
    );
  }

  void _onLoadFailed(
    _AssistantLoadFailed event,
    Emitter<AssistantState> emit,
  ) {
    emit(
      state.copyWith(
        loading: false,
        error: 'Riwayat chat tidak dapat dimuat. Coba lagi.',
      ),
    );
  }

  void _onStatusChanged(
    _AssistantStatusChanged event,
    Emitter<AssistantState> emit,
  ) {
    emit(state.copyWith(statusText: event.status));
  }

  Future<void> _onMessageSent(
    AssistantMessageSent event,
    Emitter<AssistantState> emit,
  ) async {
    if (state.sending || event.text.trim().isEmpty) return;
    emit(
      state.copyWith(
        sending: true,
        statusText: 'Ceila sedang memproses...',
        clearError: true,
      ),
    );
    try {
      await _orchestrator.sendUserMessage(
        event.text,
        onStatus: (status) => add(_AssistantStatusChanged(status)),
      );
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
    } finally {
      emit(state.copyWith(sending: false, clearStatus: true));
    }
  }

  Future<void> _onActionConfirmed(
    AssistantActionConfirmed event,
    Emitter<AssistantState> emit,
  ) async {
    if (state.sending) return;
    emit(state.copyWith(sending: true, statusText: 'Memproses konfirmasi...'));
    try {
      await _orchestrator.confirmAction(
        messageId: event.messageId,
        card: event.card,
        approved: event.approved,
      );
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
    } finally {
      emit(state.copyWith(sending: false, clearStatus: true));
    }
  }

  Future<void> _onChatCleared(
    AssistantChatCleared event,
    Emitter<AssistantState> emit,
  ) async {
    await _db.clearChatMessages();
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}

class _AssistantMessagesUpdated extends AssistantEvent {
  final List<ChatMessage> messages;
  const _AssistantMessagesUpdated(this.messages);
  @override
  List<Object?> get props => [messages];
}

class _AssistantLoadFailed extends AssistantEvent {
  const _AssistantLoadFailed();
}

class _AssistantStatusChanged extends AssistantEvent {
  final String status;
  const _AssistantStatusChanged(this.status);
  @override
  List<Object?> get props => [status];
}
