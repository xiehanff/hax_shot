import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/ai_chat_history_message.dart';
import 'ai_backend.dart';

/// Streaming Anthropic Messages transport for API-key routes.
class AnthropicMessagesBackend implements AiBackend {
  const AnthropicMessagesBackend({
    required this.endpoint,
    required this.model,
    required this.apiKey,
  });

  final String endpoint;
  final String model;
  final String apiKey;

  @override
  Stream<AiStreamEvent> chat(AiBackendRequest request) async* {
    final client = http.Client();
    final messagesPath = endpoint.endsWith('/v1')
        ? '/messages'
        : '/v1/messages';
    final system = [
      if (request.systemPrompt case final String prompt) prompt,
      for (final entry in request.history)
        if (entry.role == AiChatHistoryRole.system) entry.content,
    ].where((part) => part.trim().isNotEmpty).join('\n\n');
    try {
      final response = await client
          .send(
            http.Request('POST', Uri.parse('$endpoint$messagesPath'))
              ..followRedirects = false
              ..headers.addAll({
                'x-api-key': apiKey,
                'anthropic-version': '2023-06-01',
                'Content-Type': 'application/json',
                'Accept': 'text/event-stream',
              })
              ..body = jsonEncode({
                'model': model,
                'max_tokens': request.options.maxOutputTokens ?? 4096,
                'stream': true,
                if (system.isNotEmpty) 'system': system,
                'messages': [
                  for (final entry in request.history)
                    if (entry.role != AiChatHistoryRole.system) _message(entry),
                ],
              }),
          )
          .timeout(const Duration(seconds: 60));
      if (response.statusCode != 200) {
        throw AnthropicMessagesException(response.statusCode);
      }

      bool emittedText = false;
      await for (final line
          in response.stream
              .timeout(const Duration(seconds: 60))
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data.isEmpty || data == '[DONE]') continue;
        final Object? event;
        try {
          event = jsonDecode(data);
        } on FormatException {
          // Some compatible gateways send non-JSON heartbeats on data lines.
          continue;
        }
        if (event is! Map<String, dynamic>) continue;
        if (event['type'] == 'error') throw const AnthropicMessagesException();
        if (event['type'] == 'message_stop') break;
        if (event['type'] != 'content_block_delta') continue;
        final delta = event['delta'];
        if (delta is! Map<String, dynamic>) continue;
        final text = delta['text'];
        final thinking = delta['thinking'];
        if (delta['type'] == 'text_delta' &&
            text is String &&
            text.isNotEmpty) {
          emittedText = true;
          yield AiStreamEvent(text: text);
        } else if (delta['type'] == 'thinking_delta' && thinking is String) {
          yield AiStreamEvent(reasoning: thinking);
        }
      }
      if (!emittedText) throw const AnthropicMessagesException();
    } on AnthropicMessagesException {
      rethrow;
    } catch (_) {
      // A gateway's error text is not trusted to omit the key or screenshot.
      throw const AnthropicMessagesException();
    } finally {
      client.close();
    }
  }

  static Map<String, dynamic> _message(AiChatHistoryMessage entry) {
    final image = entry.image;
    return {
      'role': entry.role == AiChatHistoryRole.assistant ? 'assistant' : 'user',
      'content': [
        if (image != null && image.bytes.isNotEmpty)
          {
            'type': 'image',
            'source': {
              'type': 'base64',
              'media_type': image.mimeType,
              'data': base64Encode(image.bytes),
            },
          },
        if (entry.content.trim().isNotEmpty)
          {'type': 'text', 'text': entry.content},
      ],
    };
  }
}

class AnthropicMessagesException implements Exception {
  const AnthropicMessagesException([this.statusCode]);

  final int? statusCode;

  @override
  String toString() {
    final status = statusCode;
    return status == null
        ? 'Anthropic Messages 请求失败或未返回正文。'
        : 'Anthropic Messages 请求失败（HTTP $status）。';
  }
}
