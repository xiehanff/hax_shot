import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hax_shot/features/ai/controllers/hax_ai_controller.dart';
import 'package:hax_shot/features/ai/models/hax_ai_connection.dart';
import 'package:hax_shot/features/ai/services/hax_ai_service.dart';
import 'package:hax_shot/features/ai/services/hax_ai_settings_store.dart';
import 'package:hax_shot/models/hax_ai_action.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('reject unsafe connection URLs without exposing the credentials', () {
    for (final url in [
      'http://example.com/v1',
      'https://fake-key@example.com/v1',
      'https://example.com/v1?token=fake-key',
      'https://example.com/v1/chat/completions',
    ]) {
      expect(
        () => HaxAiConnection.custom(
          baseUrl: url,
          model: 'test-model',
          apiKey: 'fake-key',
          supportsImages: false,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.toString().contains('fake-key'),
            'contains key',
            false,
          ),
        ),
      );
    }
  });

  test(
    'reuse a custom key only at the same normalized address and protocol',
    () {
      final saved = HaxAiConnection.custom(
        baseUrl: 'https://example.com/v1/',
        model: 'old-model',
        apiKey: 'mock-key',
        supportsImages: true,
      );
      HaxAiConnection edit(String url, HaxAiProtocol protocol) =>
          HaxAiConnection.custom(
            baseUrl: url,
            model: 'new-model',
            apiKey: '',
            supportsImages: false,
            protocol: protocol,
            previous: saved,
          );
      expect(edit('https://EXAMPLE.com/v1', saved.protocol).apiKey, 'mock-key');
      expect(
        () => edit('https://example.com/v2', saved.protocol),
        throwsFormatException,
      );
      expect(
        () => edit('https://other.example.com/v1', saved.protocol),
        throwsFormatException,
      );
      expect(
        () => edit(saved.baseUrl, HaxAiProtocol.anthropicMessages),
        throwsFormatException,
      );
    },
  );

  test(
    'follow-ups use original image; provider change isolates history and keys',
    () async {
      SharedPreferences.setMockInitialValues({
        'hax_shot.deepseek_api_key': 'mock-default-key',
      });
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests =
          <({String path, String? key, Map<String, dynamic> body})>[];
      server.listen((request) async {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        requests.add((
          path: request.uri.path,
          key:
              request.headers.value(HttpHeaders.authorizationHeader) ??
              request.headers.value('x-api-key'),
          body: body,
        ));
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        if (request.uri.path == '/redirect/chat/completions') {
          request.response.statusCode = HttpStatus.temporaryRedirect;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            '/vision/chat/completions',
          );
          request.response.write('private-gateway-detail');
          await request.response.close();
          return;
        }
        request.response.add(
          utf8.encode(
            request.uri.path == '/empty/chat/completions'
                ? 'data: [DONE]\n\n'
                : request.uri.path.endsWith('/messages')
                ? 'data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"模拟回答"}}\n\n'
                      'data: heartbeat\n\n'
                      'data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"继续"}}\n\n'
                      'data: {"type":"message_stop"}\n\n'
                : 'data: {"choices":[{"delta":{"content":"模拟回答"}}]}\n\n'
                      'data: [DONE]\n\n',
          ),
        );
        await request.response.close();
      });

      final store = HaxAiSettingsStore();
      final service = HaxAiService(settingsStore: store);
      final controller = HaxAiController(service: service);
      addTearDown(controller.dispose);
      await service.init();

      HaxAiConnection profile(
        String path,
        String key, {
        required bool images,
      }) => HaxAiConnection.custom(
        baseUrl: 'http://127.0.0.1:${server.port}/$path/',
        model: 'test-model',
        apiKey: key,
        supportsImages: images,
      );
      await controller.saveCustomConnection(
        profile('vision', 'mock-vision-key', images: true),
      );
      await controller.sendScreenshotAction(
        action: HaxAiAction.extractText,
        pngBytes: Uint8List.fromList([1, 2, 3]),
      );
      await controller.sendText('翻译第二段');
      expect(requests, hasLength(2));
      final followup = requests.last;
      expect(followup.path, '/vision/chat/completions');
      expect(followup.key, 'Bearer mock-vision-key');
      expect(followup.body, isNot(contains('reasoning_effort')));
      final messages = (followup.body['messages'] as List).cast<Map>();
      expect(messages.map((it) => it['role']), [
        'system',
        'user',
        'assistant',
        'user',
      ]);
      expect(messages.first['content'], isNot(contains('只输出一个代码块')));
      expect(
        messages.first['content'],
        contains('plume_follow_up_suggestions'),
      );
      expect(jsonEncode(messages[1]), contains('data:image/png;base64,AQID'));
      expect(messages.last['content'], '翻译第二段');

      await controller.saveCustomConnection(
        profile('text', 'mock-text-key', images: false),
      );
      expect(controller.messages, isEmpty);
      expect((await store.loadCustomConnection())?.apiKey, 'mock-text-key');
      expect(await store.loadApiKey(), 'mock-default-key');
      await controller.sendScreenshotAction(
        action: HaxAiAction.explain,
        pngBytes: Uint8List.fromList([1, 2, 3]),
      );
      expect(
        requests,
        hasLength(2),
      ); // Text-only models must not see the image.
      await controller.sendText('新的文字问题');
      expect(requests, hasLength(3));
      expect(requests.last.path, '/text/chat/completions');
      expect(requests.last.key, 'Bearer mock-text-key');
      expect(jsonEncode(requests.last.body), isNot(contains('data:image')));
      expect(jsonEncode(requests.last.body), isNot(contains('翻译第二段')));

      await controller.saveCustomConnection(
        HaxAiConnection.custom(
          baseUrl: 'http://127.0.0.1:${server.port}/anthropic',
          model: 'test-messages-model',
          apiKey: 'mock-anthropic-key',
          supportsImages: true,
          protocol: HaxAiProtocol.anthropicMessages,
        ),
      );
      await controller.sendScreenshotAction(
        action: HaxAiAction.explain,
        pngBytes: Uint8List.fromList([1, 2, 3]),
      );
      await controller.sendText('详细说说原图');
      expect(requests, hasLength(5));
      final anthropicTurn = requests.last;
      expect(anthropicTurn.path, '/anthropic/v1/messages');
      expect(anthropicTurn.key, 'mock-anthropic-key');
      expect(anthropicTurn.body['model'], 'test-messages-model');
      final anthropicHistory = (anthropicTurn.body['messages'] as List)
          .cast<Map>();
      expect(anthropicHistory.map((it) => it['role']), [
        'user',
        'assistant',
        'user',
      ]);
      expect(
        jsonEncode(anthropicHistory.first['content']),
        contains('"data":"AQID"'),
      );
      expect(jsonEncode(anthropicHistory.last['content']), contains('详细说说原图'));
      expect(controller.messages.last.isError, isFalse);
      expect(controller.messages.last.text, '模拟回答继续');
      expect(
        (await store.loadCustomConnection())?.protocol,
        HaxAiProtocol.anthropicMessages,
      );

      await controller.saveCustomConnection(
        profile('empty', 'mock-empty-key', images: false),
      );
      await controller.sendText('空正文不能抛到界面回调');
      expect(controller.messages.last.isError, isTrue);
      expect(controller.messages.last.text, contains('没有返回可展示的内容'));
      expect(controller.isLoading, isFalse);

      final countBeforeRedirect = requests.length;
      await controller.saveCustomConnection(
        profile('redirect', 'mock-scoped-key', images: false),
      );
      await controller.sendText('不要跟随跳转');
      expect(requests, hasLength(countBeforeRedirect + 1));
      expect(controller.messages.last.text, contains('接口返回重定向'));
      expect(
        controller.messages.last.text,
        isNot(contains('private-gateway-detail')),
      );
    },
  );
}
