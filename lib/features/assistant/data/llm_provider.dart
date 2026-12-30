import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/entities/assistant_config.dart';

class LlmException implements Exception {
  final String message;
  final int? statusCode;

  const LlmException(this.message, {this.statusCode});

  @override
  String toString() => 'LlmException($statusCode): $message';
}

class LlmToolDefinition {
  final String name;
  final String description;
  final Map<String, Object?> parameters;

  const LlmToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });
}

class LlmToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> arguments;

  const LlmToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });
}

enum LlmMessageRole { user, assistant, tool }

class LlmMessage {
  final LlmMessageRole role;
  final String text;
  final List<LlmToolCall> toolCalls;

  /// See [LlmResponse.providerContent].
  final Map<String, dynamic>? providerContent;
  final String? toolCallId;
  final String? toolName;

  const LlmMessage.user(this.text)
    : role = LlmMessageRole.user,
      providerContent = null,
      toolCalls = const [],
      toolCallId = null,
      toolName = null;

  const LlmMessage.assistant({
    this.text = '',
    this.toolCalls = const [],
    this.providerContent,
  }) : role = LlmMessageRole.assistant,
       toolCallId = null,
       toolName = null;

  const LlmMessage.tool({
    required String this.toolCallId,
    required String this.toolName,
    required String resultJson,
  }) : role = LlmMessageRole.tool,
       text = resultJson,
       providerContent = null,
       toolCalls = const [];
}

class LlmResponse {
  final String text;
  final List<LlmToolCall> toolCalls;

  /// The provider's own message, sent back unchanged on the next turn. Gemini
  /// attaches thought signatures to tool calls and needs them returned.
  final Map<String, dynamic>? providerContent;

  const LlmResponse({
    this.text = '',
    this.toolCalls = const [],
    this.providerContent,
  });

  bool get hasToolCalls => toolCalls.isNotEmpty;
}

abstract interface class LlmProvider {
  Future<LlmResponse> generate({
    required AssistantConfig config,
    required String apiKey,
    required String systemPrompt,
    required List<LlmMessage> messages,
    required List<LlmToolDefinition> tools,
  });
}

class HttpLlmProvider implements LlmProvider {
  static const _timeout = Duration(seconds: 25);
  static const _localCallId = 'gemini_call_';

  final String _geminiBaseUrl;

  HttpLlmProvider({
    this._geminiBaseUrl = 'https://generativelanguage.googleapis.com/v1beta',
  });

  @override
  Future<LlmResponse> generate({
    required AssistantConfig config,
    required String apiKey,
    required String systemPrompt,
    required List<LlmMessage> messages,
    required List<LlmToolDefinition> tools,
  }) {
    return switch (config.provider) {
      AssistantProviderKind.gemini => _generateGemini(
        model: config.model,
        apiKey: apiKey,
        systemPrompt: systemPrompt,
        messages: messages,
        tools: tools,
      ),
      AssistantProviderKind.openAiCompatible => _generateOpenAiCompatible(
        baseUrl: config.baseUrl,
        model: config.model,
        apiKey: apiKey,
        systemPrompt: systemPrompt,
        messages: messages,
        tools: tools,
      ),
      AssistantProviderKind.offline => throw const LlmException(
        'Asisten sedang dalam mode offline.',
      ),
    };
  }

  Future<LlmResponse> _generateGemini({
    required String model,
    required String apiKey,
    required String systemPrompt,
    required List<LlmMessage> messages,
    required List<LlmToolDefinition> tools,
  }) async {
    final encodedModel = Uri.encodeComponent(model.trim());
    final uri = Uri.parse(
      '$_geminiBaseUrl/models/$encodedModel:generateContent',
    );

    final contents = <Map<String, Object?>>[];
    // Gemini wants the results of parallel calls together in one message.
    List<Map<String, Object?>>? toolResults;
    for (final msg in messages) {
      if (msg.role != LlmMessageRole.tool) toolResults = null;
      switch (msg.role) {
        case LlmMessageRole.user:
          contents.add({
            'role': 'user',
            'parts': [
              {'text': msg.text},
            ],
          });
        case LlmMessageRole.assistant:
          if (msg.providerContent != null) {
            contents.add(msg.providerContent!);
            continue;
          }
          final parts = <Map<String, Object?>>[];
          if (msg.text.isNotEmpty) {
            parts.add({'text': msg.text});
          }
          for (final call in msg.toolCalls) {
            parts.add({
              'functionCall': {'name': call.name, 'args': call.arguments},
            });
          }
          if (parts.isNotEmpty) {
            contents.add({'role': 'model', 'parts': parts});
          }
        case LlmMessageRole.tool:
          Object parsedResult;
          try {
            parsedResult = jsonDecode(msg.text);
          } on Object {
            parsedResult = {'result': msg.text};
          }
          final callId = msg.toolCallId ?? '';
          final result = <String, Object?>{
            'functionResponse': {
              if (callId.isNotEmpty && !callId.startsWith(_localCallId))
                'id': callId,
              'name': msg.toolName ?? 'tool',
              'response': parsedResult is Map
                  ? parsedResult
                  : {'result': parsedResult},
            },
          };
          if (toolResults != null) {
            toolResults.add(result);
          } else {
            toolResults = [result];
            contents.add({'role': 'user', 'parts': toolResults});
          }
      }
    }

    final payload = <String, Object?>{
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt},
        ],
      },
      'contents': contents,
      if (tools.isNotEmpty)
        'tools': [
          {
            'functionDeclarations': [
              for (final t in tools)
                {
                  'name': t.name,
                  'description': t.description,
                  'parameters': t.parameters,
                },
            ],
          },
        ],
      'generationConfig': {'temperature': 0.3},
    };

    final body = await _postJson(
      uri,
      headers: {'x-goog-api-key': apiKey},
      payload: payload,
    );

    final candidates = body['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const LlmException('Respons Gemini kosong. Coba lagi.');
    }
    final content = (candidates.first as Map)['content'];
    final parts = content is Map ? content['parts'] : null;
    if (parts is! List) {
      return const LlmResponse();
    }

    final textBuffer = StringBuffer();
    final calls = <LlmToolCall>[];
    var callIndex = 0;
    for (final part in parts.whereType<Map>()) {
      final text = part['text'];
      if (text is String && text.isNotEmpty) {
        if (textBuffer.isNotEmpty) textBuffer.writeln();
        textBuffer.write(text);
      }
      final fc = part['functionCall'];
      if (fc is Map && fc['name'] is String) {
        final rawArgs = fc['args'];
        calls.add(
          LlmToolCall(
            id: fc['id'] is String
                ? fc['id'] as String
                : '$_localCallId${callIndex++}',
            name: fc['name'] as String,
            arguments: rawArgs is Map
                ? Map<String, dynamic>.from(rawArgs)
                : const {},
          ),
        );
      }
    }
    return LlmResponse(
      text: textBuffer.toString().trim(),
      toolCalls: calls,
      providerContent: Map<String, dynamic>.from(content as Map),
    );
  }

  Future<LlmResponse> _generateOpenAiCompatible({
    required String baseUrl,
    required String model,
    required String apiKey,
    required String systemPrompt,
    required List<LlmMessage> messages,
    required List<LlmToolDefinition> tools,
  }) async {
    final urlError = AssistantConfig.baseUrlError(baseUrl);
    if (urlError != null) throw LlmException(urlError);
    final normalizedBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$normalizedBase/chat/completions');

    final wireMessages = <Map<String, Object?>>[
      {'role': 'system', 'content': systemPrompt},
    ];
    for (final msg in messages) {
      switch (msg.role) {
        case LlmMessageRole.user:
          wireMessages.add({'role': 'user', 'content': msg.text});
        case LlmMessageRole.assistant:
          wireMessages.add({
            'role': 'assistant',
            'content': msg.text.isEmpty ? null : msg.text,
            if (msg.toolCalls.isNotEmpty)
              'tool_calls': [
                for (final c in msg.toolCalls)
                  {
                    'id': c.id,
                    'type': 'function',
                    'function': {
                      'name': c.name,
                      'arguments': jsonEncode(c.arguments),
                    },
                  },
              ],
          });
        case LlmMessageRole.tool:
          wireMessages.add({
            'role': 'tool',
            'tool_call_id': msg.toolCallId ?? '',
            'content': msg.text,
          });
      }
    }

    final payload = <String, Object?>{
      'model': model.trim(),
      'temperature': 0.3,
      'messages': wireMessages,
      if (tools.isNotEmpty)
        'tools': [
          for (final t in tools)
            {
              'type': 'function',
              'function': {
                'name': t.name,
                'description': t.description,
                'parameters': t.parameters,
              },
            },
        ],
    };

    final body = await _postJson(
      uri,
      headers: {'Authorization': 'Bearer $apiKey'},
      payload: payload,
    );

    final choices = body['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const LlmException('Respons API kosong. Coba lagi.');
    }
    final message = (choices.first as Map)['message'];
    if (message is! Map) return const LlmResponse();

    final text = message['content'] is String
        ? (message['content'] as String).trim()
        : '';
    final calls = <LlmToolCall>[];
    final rawCalls = message['tool_calls'];
    if (rawCalls is List) {
      for (final item in rawCalls.whereType<Map>()) {
        final fn = item['function'];
        if (fn is! Map || fn['name'] is! String) continue;
        Map<String, dynamic> args = const {};
        final rawArgs = fn['arguments'];
        if (rawArgs is String && rawArgs.isNotEmpty) {
          try {
            final parsed = jsonDecode(rawArgs);
            if (parsed is Map) args = Map<String, dynamic>.from(parsed);
          } on Object {
            args = const {};
          }
        } else if (rawArgs is Map) {
          args = Map<String, dynamic>.from(rawArgs);
        }
        calls.add(
          LlmToolCall(
            id: item['id'] is String ? item['id'] as String : 'call_${calls.length}',
            name: fn['name'] as String,
            arguments: args,
          ),
        );
      }
    }
    return LlmResponse(text: text, toolCalls: calls);
  }

  Future<Map<String, dynamic>> _postJson(
    Uri uri, {
    required Map<String, String> headers,
    required Map<String, Object?> payload,
  }) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final request = await client.postUrl(uri).timeout(_timeout);
      request.headers.contentType = ContentType.json;
      headers.forEach(request.headers.set);
      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close().timeout(_timeout);
      final rawText = await response.transform(utf8.decoder).join().timeout(_timeout);
      Map<String, dynamic>? decoded;
      try {
        final parsed = jsonDecode(rawText);
        if (parsed is Map) decoded = Map<String, dynamic>.from(parsed);
      } on Object {
        decoded = null;
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final apiMessage = _extractErrorMessage(decoded) ?? 'HTTP ${response.statusCode}';
        final friendly = switch (response.statusCode) {
          400 => 'Permintaan ditolak ($apiMessage). Periksa nama model atau format endpoint.',
          401 || 403 => 'API key tidak valid atau tidak punya izin ($apiMessage).',
          404 => 'Model atau endpoint tidak ditemukan ($apiMessage).',
          429 => 'Batas kuota API tercapai sementara. Coba lagi sebentar lagi.',
          _ => 'Server AI bermasalah ($apiMessage).',
        };
        throw LlmException(friendly, statusCode: response.statusCode);
      }

      if (decoded == null) {
        throw const LlmException('Format respons AI tidak valid.');
      }
      return decoded;
    } on TimeoutException {
      throw const LlmException('Koneksi ke server AI habis waktu. Coba lagi.');
    } on SocketException {
      throw const LlmException('Tidak ada koneksi internet.');
    } on HandshakeException {
      throw const LlmException('Koneksi aman (TLS) ke server AI gagal.');
    } on HttpException {
      throw const LlmException('Koneksi ke server AI terputus. Coba lagi.');
    } finally {
      client.close(force: true);
    }
  }

  String? _extractErrorMessage(Map<String, dynamic>? body) {
    if (body == null) return null;
    final error = body['error'];
    if (error is Map && error['message'] is String) {
      return error['message'] as String;
    }
    if (error is String) return error;
    if (body['message'] is String) return body['message'] as String;
    return null;
  }
}
