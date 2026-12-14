import 'dart:convert';

import 'package:plume_ai_chat/plume_ai_chat.dart' show DeepSeekBackend;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/hax_ai_connection.dart';

class HaxAiSettingsStore {
  static const _customConnectionKey = 'hax_shot.custom_ai_connection.v1';
  static const String _apiKeyStorageKey = 'hax_shot.deepseek_api_key';

  Future<String> loadApiKey() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_apiKeyStorageKey) ?? '';
  }

  Future<void> saveApiKey(String apiKey) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_apiKeyStorageKey, apiKey.trim());
  }

  Future<HaxAiConnection?> loadCustomConnection() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    final raw = preferences.getString(_customConnectionKey);
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw);
      if (value is! Map<String, dynamic>) return null;
      return HaxAiConnection.custom(
        baseUrl: value['baseUrl'] as String,
        model: value['model'] as String,
        apiKey: value['apiKey'] as String,
        supportsImages: value['supportsImages'] == true,
        protocol: value['protocol'] == HaxAiProtocol.anthropicMessages.name
            ? HaxAiProtocol.anthropicMessages
            : HaxAiProtocol.openAiCompletions,
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<HaxAiConnection?> loadEditableConnection() async =>
      await loadCustomConnection() ?? legacyConnection(await loadApiKey());

  // Surface a saved legacy route as ordinary editable configuration. Don't
  // persist a migration just by opening settings.
  static HaxAiConnection? legacyConnection(String savedKey) {
    if (savedKey.trim().isEmpty) return null;
    try {
      return HaxAiConnection.custom(
        baseUrl: DeepSeekBackend.defaultEndpoint,
        model: DeepSeekBackend.defaultModel,
        apiKey: savedKey,
        supportsImages: true,
      );
    } on FormatException {
      return null;
    }
  }

  Future<void> saveCustomConnection(HaxAiConnection? connection) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = connection == null
        ? await preferences.remove(_customConnectionKey)
        : await preferences.setString(
            _customConnectionKey,
            jsonEncode({
              'baseUrl': connection.baseUrl,
              'model': connection.model,
              'apiKey': connection.apiKey,
              'supportsImages': connection.supportsImages,
              'protocol': connection.protocol.name,
            }),
          );
    if (!saved) throw StateError('无法保存 AI 连接设置');
  }
}
