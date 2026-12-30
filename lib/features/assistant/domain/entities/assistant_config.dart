import 'dart:convert';

import 'package:equatable/equatable.dart';

enum AssistantProviderKind { offline, gemini, openAiCompatible }

class AssistantConfig extends Equatable {
  static const defaultGeminiModel = 'gemini-3.5-flash-lite';
  static const defaultOpenAiBaseUrl = 'https://api.groq.com/openai/v1';
  static const defaultOpenAiModel = 'openai/gpt-oss-120b';

  /// Former defaults that the providers have shut down, and what replaces them.
  static const retiredModels = {
    'gemini-2.5-flash': defaultGeminiModel,
    'llama-3.3-70b-versatile': defaultOpenAiModel,
    'meta-llama/llama-3.3-70b-instruct:free': 'openrouter/free',
  };

  /// Explains why [raw] cannot be used as a base URL, or returns `null`.
  ///
  /// Plain http would expose the API key, so it is only allowed for servers on
  /// this device or the local network (such as Ollama).
  static String? baseUrlError(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.host.isEmpty) {
      return 'Base URL tidak valid. Contoh: $defaultOpenAiBaseUrl';
    }
    if (uri.isScheme('https')) return null;
    if (uri.isScheme('http') && _isLocalHost(uri.host)) return null;
    return 'Base URL harus memakai https agar API key tidak bocor.';
  }

  static bool _isLocalHost(String host) {
    if (host == 'localhost') return true;
    final parts = host.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) {
      return false;
    }
    final [a!, b!, _, _] = parts;
    return a == 127 ||
        a == 10 ||
        (a == 192 && b == 168) ||
        (a == 172 && b >= 16 && b <= 31);
  }

  final AssistantProviderKind provider;
  final String model;
  final String baseUrl;
  final bool hasApiKey;

  const AssistantConfig({
    this.provider = AssistantProviderKind.offline,
    this.model = defaultGeminiModel,
    this.baseUrl = defaultOpenAiBaseUrl,
    this.hasApiKey = false,
  });

  bool get isAiReady => provider != AssistantProviderKind.offline && hasApiKey;

  String get displayLabel => switch (provider) {
    AssistantProviderKind.offline => 'Mode offline',
    AssistantProviderKind.gemini =>
      hasApiKey ? 'Gemini ($model)' : 'Gemini (butuh API key)',
    AssistantProviderKind.openAiCompatible =>
      hasApiKey ? 'OpenAI API ($model)' : 'OpenAI API (butuh API key)',
  };

  AssistantConfig copyWith({
    AssistantProviderKind? provider,
    String? model,
    String? baseUrl,
    bool? hasApiKey,
  }) {
    return AssistantConfig(
      provider: provider ?? this.provider,
      model: model ?? this.model,
      baseUrl: baseUrl ?? this.baseUrl,
      hasApiKey: hasApiKey ?? this.hasApiKey,
    );
  }

  @override
  List<Object?> get props => [provider, model, baseUrl, hasApiKey];
}

/// Structured action card stored alongside an assistant reply in `ChatMessages`.
class AssistantActionCard extends Equatable {
  final String kind;
  final String title;
  final String subtitle;
  final int? targetId;
  final bool resolved;

  /// The new values that `confirm_update_entry` applies once confirmed.
  final Map<String, dynamic>? changes;

  const AssistantActionCard({
    required this.kind,
    required this.title,
    required this.subtitle,
    this.targetId,
    this.resolved = false,
    this.changes,
  });

  bool get needsConfirmation =>
      !resolved &&
      (kind == 'confirm_delete_entry' ||
          kind == 'confirm_delete_memory' ||
          kind == 'confirm_update_entry');

  AssistantActionCard copyWith({bool? resolved}) => AssistantActionCard(
    kind: kind,
    title: title,
    subtitle: subtitle,
    targetId: targetId,
    resolved: resolved ?? this.resolved,
    changes: changes,
  );

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'title': title,
    'subtitle': subtitle,
    if (targetId != null) 'targetId': targetId,
    'resolved': resolved,
    if (changes != null) 'changes': changes,
  };

  static AssistantActionCard? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = raw['kind'];
    final title = raw['title'];
    final subtitle = raw['subtitle'];
    if (kind is! String || title is! String || subtitle is! String) {
      return null;
    }
    final targetRaw = raw['targetId'];
    final changesRaw = raw['changes'];
    return AssistantActionCard(
      kind: kind,
      title: title,
      subtitle: subtitle,
      targetId: targetRaw is int ? targetRaw : null,
      resolved: raw['resolved'] == true,
      changes: changesRaw is Map ? Map<String, dynamic>.from(changesRaw) : null,
    );
  }

  static String? encodeList(List<AssistantActionCard> cards) {
    if (cards.isEmpty) return null;
    return jsonEncode(cards.map((c) => c.toJson()).toList());
  }

  static List<AssistantActionCard> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .map(fromJson)
          .whereType<AssistantActionCard>()
          .toList();
    } on Object {
      return const [];
    }
  }

  @override
  List<Object?> get props => [kind, title, subtitle, targetId, resolved, changes];
}
