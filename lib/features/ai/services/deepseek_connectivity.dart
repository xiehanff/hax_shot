import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:plume_ai_chat/plume_ai_chat.dart';

/// DeepSeek 连通性测试：设置里「测试连接」按钮用的就是它。
///
/// 走和真实对话**同一条链路**（同一个 [DeepSeekBackend]、端点和默认模型）发一次
/// 最小请求（`maxOutputTokens: 1`）：收到第一个流事件就算连通，随即关闭连接，
/// 服务端停止生成。只打 `/models` 这类轻量端点证明不了「这个 Key 能用这个模型」，
/// 所以不这么做。
abstract final class DeepSeekConnectivity {
  /// 等第一个流事件的上限；超了按「网络不通或服务端无响应」处理。
  static const timeout = Duration(seconds: 20);

  /// 返回从发出请求到收到第一个流事件的耗时。
  ///
  /// 失败时抛出：[DeepSeekBackendException]（Key 为空、认证失败、HTTP 错误、
  /// 网络不可达）或 [TimeoutException]（[timeout] 内没有收到任何流事件）。
  static Future<Duration> probe(String apiKey) async {
    // 显式创建独立 http.Client 并在 finally 先 close()：async* 生成器内部如果卡在
    // client.send()（60s 超时），单调 StreamIterator.cancel() 会等到 send() 返回才结束；
    // 先关闭 client 可立刻中止底层连接，保证 20s 超时真正生效且不残留挂起连接。
    final client = http.Client();
    final backend = DeepSeekBackend(
      apiKeyProvider: () => apiKey,
      httpClient: client,
    );
    final watch = Stopwatch()..start();
    final events = StreamIterator<AiStreamEvent>(
      backend.chat(
        const AiBackendRequest(
          history: [AiChatHistoryMessage.user(content: 'ping')],
          options: AiRequestOptions(maxOutputTokens: 1),
        ),
      ),
    );
    try {
      final bool connected = await events.moveNext().timeout(timeout);
      if (!connected) {
        throw const DeepSeekBackendException('DeepSeek 没有返回任何内容。');
      }
      return watch.elapsed;
    } finally {
      client.close();
      unawaited(events.cancel());
    }
  }
}
