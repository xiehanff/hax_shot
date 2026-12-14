import 'package:plume_ai_chat/plume_ai_chat.dart';

import '../models/hax_ai_connection.dart';
import '../models/hax_ai_state.dart';
import 'hax_ai_settings_store.dart';

/// HaxShot 对共享 AI 对话运行时的宿主适配。
///
/// 对话历史、流式状态和请求取消均由 [plume_ai_chat] 持有；本服务只负责
/// 接口配置、凭据与宿主侧初始化状态。
class HaxAiService {
  HaxAiService({required this._settingsStore}) {
    session = AiChatSession(backend: _ConnectionBackend(_chat));
    chatController = AiChatController(session: session);
  }

  final HaxAiSettingsStore _settingsStore;
  late final AiChatSession session;
  late final AiChatController chatController;

  HaxAiState _state = const HaxAiState(loading: true);
  Future<void>? _initFuture;
  String _apiKey = '';
  HaxAiConnection? _customConnection;
  bool _apiKeyOverridden = false;
  bool _defaultKeySaved = false;
  bool _disposed = false;

  HaxAiState get state => _state;
  HaxAiConnection? get customConnection => _customConnection;
  HaxAiConnection? get editableConnection =>
      _customConnection ?? HaxAiSettingsStore.legacyConnection(_apiKey);
  bool get hasActiveKey => (_customConnection?.apiKey ?? _apiKey).isNotEmpty;

  /// 初始化凭据。缓存 Future，避免宿主重复初始化时发生竞态。
  Future<void> init() {
    return _initFuture ??= _loadState();
  }

  Future<void> _loadState() async {
    try {
      _customConnection = await _settingsStore.loadCustomConnection();
      final String storedApiKey = (await _settingsStore.loadApiKey()).trim();
      if (!_defaultKeySaved) _apiKey = storedApiKey;
      _state = HaxAiState(apiKey: _apiKeyOverridden ? _state.apiKey : _apiKey);
    } finally {
      // 即使 SharedPreferences 初始化失败，也不能让 UI 永久停留在 loading。
      _state = _state.copyWith(loading: false);
    }
  }

  Stream<AiStreamEvent> _chat(AiBackendRequest request) {
    // Capture the entire route together; an in-flight turn cannot pick up a
    // key or an endpoint from a configuration saved after the turn started.
    final connection = _customConnection;
    final key = connection?.apiKey ?? _apiKey;
    if (connection == null) {
      return DeepSeekBackend(apiKeyProvider: () => key).chat(request);
    }
    return _chatCustom(connection, request);
  }

  Stream<AiStreamEvent> _chatCustom(
    HaxAiConnection connection,
    AiBackendRequest request,
  ) async* {
    if (!connection.supportsImages &&
        request.history.any(
          (message) => message.image?.bytes.isNotEmpty ?? false,
        )) {
      throw const DeepSeekBackendException(
        '当前模型未启用图片输入。请切换到支持图片的模型，或开启一个纯文字对话。',
      );
    }
    try {
      final AiBackend backend = switch (connection.protocol) {
        HaxAiProtocol.openAiCompletions => DeepSeekBackend(
          apiKeyProvider: () => connection.apiKey,
          endpoint: connection.baseUrl,
          model: connection.model,
          reasoningEffort: null,
        ),
        HaxAiProtocol.anthropicMessages => AnthropicMessagesBackend(
          apiKey: connection.apiKey,
          endpoint: connection.baseUrl,
          model: connection.model,
        ),
      };
      // yield* forwards stream errors unchanged; consume the stream here so
      // gateway errors pass through the redaction below.
      await for (final event in backend.chat(request)) {
        yield event;
      }
    } on DeepSeekBackendException catch (error) {
      throw _customError(error.statusCode);
    } on AnthropicMessagesException catch (error) {
      throw _customError(error.statusCode);
    }
  }

  DeepSeekBackendException _customError(int? status) {
    // A custom provider can echo secrets or the screenshot in its error body.
    return DeepSeekBackendException(switch (status) {
      401 || 403 => '自定义接口认证失败，请检查该接口的 API Key 或权限。',
      int code when code >= 300 && code < 400 =>
        '接口返回重定向（HTTP $status）。为保护 Key 和截图，请填写最终 Base URL。',
      null => '自定义接口连接失败，请检查地址、网络和流式响应。',
      _ => '自定义接口请求失败（HTTP $status），请检查地址与模型 ID。',
    });
  }

  Future<void> saveCustomConnection(HaxAiConnection? connection) async {
    await _settingsStore.saveCustomConnection(connection);
    if (_disposed) return;
    // Invalidate queued turns before publishing the new provider.
    chatController.newConversation();
    _customConnection = connection;
  }

  /// 更新当前输入中的凭据。持久化仍由 [saveApiKey] 明确完成。
  void updateApiKey(String apiKey) {
    if (_disposed) return;
    _apiKeyOverridden = true;
    _state = _state.copyWith(apiKey: apiKey.trim());
  }

  Future<void> saveApiKey(String apiKey) async {
    if (_disposed) return;
    final String value = apiKey.trim();
    await _settingsStore.saveApiKey(value);
    if (_disposed) return;
    _apiKeyOverridden = true;
    _defaultKeySaved = true;
    _apiKey = value;
    _state = _state.copyWith(apiKey: value);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    chatController.onClose();
  }
}

class _ConnectionBackend implements AiBackend {
  const _ConnectionBackend(this.dispatch);

  final Stream<AiStreamEvent> Function(AiBackendRequest) dispatch;

  @override
  Stream<AiStreamEvent> chat(AiBackendRequest request) => dispatch(request);
}
