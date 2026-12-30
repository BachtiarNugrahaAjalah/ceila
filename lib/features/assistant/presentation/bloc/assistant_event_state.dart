import 'package:equatable/equatable.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/assistant_config.dart';

class AssistantState extends Equatable {
  final List<ChatMessage> messages;
  final AssistantConfig config;
  final bool loading;
  final bool sending;
  final String? statusText;
  final String? error;

  const AssistantState({
    this.messages = const [],
    this.config = const AssistantConfig(),
    this.loading = true,
    this.sending = false,
    this.statusText,
    this.error,
  });

  AssistantState copyWith({
    List<ChatMessage>? messages,
    AssistantConfig? config,
    bool? loading,
    bool? sending,
    String? statusText,
    bool clearStatus = false,
    String? error,
    bool clearError = false,
  }) {
    return AssistantState(
      messages: messages ?? this.messages,
      config: config ?? this.config,
      loading: loading ?? this.loading,
      sending: sending ?? this.sending,
      statusText: clearStatus ? null : (statusText ?? this.statusText),
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  List<Object?> get props => [
    messages,
    config,
    loading,
    sending,
    statusText,
    error,
  ];
}

abstract class AssistantEvent extends Equatable {
  const AssistantEvent();
  @override
  List<Object?> get props => [];
}

class AssistantStarted extends AssistantEvent {
  const AssistantStarted();
}

class AssistantConfigReloaded extends AssistantEvent {
  const AssistantConfigReloaded();
}

class AssistantMessageSent extends AssistantEvent {
  final String text;
  const AssistantMessageSent(this.text);
  @override
  List<Object?> get props => [text];
}

class AssistantActionConfirmed extends AssistantEvent {
  final int messageId;
  final AssistantActionCard card;
  final bool approved;
  const AssistantActionConfirmed({
    required this.messageId,
    required this.card,
    required this.approved,
  });
  @override
  List<Object?> get props => [messageId, card, approved];
}

class AssistantChatCleared extends AssistantEvent {
  const AssistantChatCleared();
}
