enum HaxAiProtocol { openAiCompletions, anthropicMessages }

/// A custom AI route with its own protocol and credential.
class HaxAiConnection {
  const HaxAiConnection._({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    required this.protocol,
    required this.supportsImages,
  });

  factory HaxAiConnection.custom({
    required String baseUrl,
    required String model,
    required String apiKey,
    required bool supportsImages,
    HaxAiProtocol protocol = HaxAiProtocol.openAiCompletions,
    HaxAiConnection? previous,
  }) {
    final text = baseUrl.trim();
    final uri = Uri.tryParse(text);
    final badAddress = RegExp(r'[\s\\\x00-\x1f\x7f]');
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        badAddress.hasMatch(text)) {
      throw const FormatException('请输入有效的 Base URL，不含账号、查询参数或片段。');
    }
    final loopback =
        uri.host == 'localhost' || uri.host == '127.0.0.1' || uri.host == '::1';
    if (uri.scheme != 'https' && !(uri.scheme == 'http' && loopback)) {
      throw const FormatException('请使用 HTTPS 地址，本机接口也可以使用 HTTP。');
    }
    final endpoint = uri.toString().replaceFirst(RegExp(r'/+$'), '');
    final path = uri.path.toLowerCase().replaceFirst(RegExp(r'/+$'), '');
    if (path.endsWith('/chat/completions') || path.endsWith('/v1/messages')) {
      throw const FormatException(
        'Base URL 不需要包含 /chat/completions 或 /v1/messages。',
      );
    }
    final modelId = model.trim();
    final enteredKey = apiKey.trim();
    final secret =
        enteredKey.isEmpty &&
            previous != null &&
            previous.baseUrl == endpoint &&
            previous.protocol == protocol
        ? previous.apiKey
        : enteredKey;
    if (modelId.isEmpty) throw const FormatException('请填写模型 ID。');
    if (secret.isEmpty || RegExp(r'[\x00-\x1f\x7f]').hasMatch(apiKey)) {
      throw const FormatException('请输入该地址和协议的 API Key。');
    }
    return HaxAiConnection._(
      baseUrl: endpoint,
      model: modelId,
      apiKey: secret,
      protocol: protocol,
      supportsImages: supportsImages,
    );
  }

  final String baseUrl;
  final String model;
  final String apiKey;
  final bool supportsImages;
  final HaxAiProtocol protocol;
}
