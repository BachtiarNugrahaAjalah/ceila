import 'dart:convert';
import 'dart:io';

import 'package:ceila/features/assistant/data/llm_provider.dart';
import 'package:ceila/features/assistant/domain/entities/assistant_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  late List<Map<String, dynamic>> requests;
  late Future<void> Function(HttpRequest request) respond;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = [];
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add(jsonDecode(body) as Map<String, dynamic>);
      await respond(request);
    });
  });

  tearDown(() => server.close(force: true));

  Future<LlmResponse> generate(
    List<LlmMessage> messages, {
    AssistantProviderKind provider = AssistantProviderKind.gemini,
    String? baseUrl,
  }) => HttpLlmProvider(geminiBaseUrl: 'http://127.0.0.1:${server.port}')
      .generate(
        config: AssistantConfig(
          provider: provider,
          model: 'm',
          baseUrl: baseUrl ?? 'http://127.0.0.1:${server.port}',
        ),
        apiKey: 'k',
        systemPrompt: 's',
        messages: messages,
        tools: const [],
      );

  test('returns Gemini tool calls with their signature and grouped results', () async {
    final modelContent = {
      'role': 'model',
      'parts': [
        {
          'functionCall': {'id': 'a1', 'name': 'one', 'args': {}},
          'thoughtSignature': 'sig',
        },
        {
          'functionCall': {'id': 'a2', 'name': 'two', 'args': {}},
        },
      ],
    };
    respond = (request) async {
      request.response.write(
        jsonEncode({
          'candidates': [
            {'content': modelContent},
          ],
        }),
      );
      await request.response.close();
    };

    final first = await generate(const [LlmMessage.user('hai')]);
    await generate([
      const LlmMessage.user('hai'),
      LlmMessage.assistant(
        toolCalls: first.toolCalls,
        providerContent: first.providerContent,
      ),
      for (final call in first.toolCalls)
        LlmMessage.tool(
          toolCallId: call.id,
          toolName: call.name,
          resultJson: '{"ok":true}',
        ),
    ]);

    final contents = requests.last['contents'] as List;
    expect(contents, hasLength(3));
    expect(contents[1], modelContent);
    final results = (contents[2] as Map)['parts'] as List;
    expect(
      results.map((part) => ((part as Map)['functionResponse'] as Map)['id']),
      ['a1', 'a2'],
    );
  });

  test('reports a dropped connection as an LlmException', () async {
    respond = (request) async {
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.destroy();
    };

    await expectLater(
      generate(const [LlmMessage.user('hai')]),
      throwsA(isA<LlmException>()),
    );
  });

  test('never sends the key to an unencrypted public address', () async {
    await expectLater(
      generate(
        const [LlmMessage.user('hai')],
        provider: AssistantProviderKind.openAiCompatible,
        baseUrl: 'http://example.com/v1',
      ),
      throwsA(
        isA<LlmException>().having((e) => e.message, 'message', contains('https')),
      ),
    );
  });
}
