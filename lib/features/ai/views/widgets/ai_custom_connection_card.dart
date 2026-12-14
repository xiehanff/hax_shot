import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/hax_ai_connection.dart';
import 'ai_colors.dart';

/// Custom provider settings shared by the tray and the chat panel.
class AiCustomConnectionCard extends StatefulWidget {
  const AiCustomConnectionCard({
    super.key,
    required this.connection,
    required this.onSave,
    required this.onReset,
    this.margin = const EdgeInsets.fromLTRB(14, 0, 14, 12),
    this.backgroundColor = AppColors.fillSubtle,
    this.borderColor = AppColors.borderSoft,
  });

  final HaxAiConnection? connection;
  final EdgeInsetsGeometry margin;
  final Color backgroundColor;
  final Color borderColor;
  final Future<void> Function(HaxAiConnection connection) onSave;
  final Future<void> Function() onReset;

  @override
  State<AiCustomConnectionCard> createState() => _AiCustomConnectionCardState();
}

class _AiCustomConnectionCardState extends State<AiCustomConnectionCard> {
  late final _baseUrl = TextEditingController(text: widget.connection?.baseUrl);
  late final _model = TextEditingController(text: widget.connection?.model);
  final _key = TextEditingController();
  late bool _vision = widget.connection?.supportsImages ?? false;
  late HaxAiProtocol _protocol =
      widget.connection?.protocol ?? HaxAiProtocol.openAiCompletions;
  bool _busy = false;
  String? _error;

  @override
  void didUpdateWidget(covariant AiCustomConnectionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.connection, oldWidget.connection)) {
      final connection = widget.connection;
      _baseUrl.text = connection?.baseUrl ?? '';
      _model.text = connection?.model ?? '';
      _vision = connection?.supportsImages ?? false;
      _protocol = connection?.protocol ?? HaxAiProtocol.openAiCompletions;
      _key.clear();
      _error = null;
    }
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _apply({required bool reset}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (reset) {
        await widget.onReset();
      } else {
        await widget.onSave(
          HaxAiConnection.custom(
            baseUrl: _baseUrl.text,
            model: _model.text,
            apiKey: _key.text,
            supportsImages: _vision,
            protocol: _protocol,
            previous: widget.connection,
          ),
        );
      }
      if (!mounted) return;
      _key.clear();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(reset ? '已切回 DeepSeek' : '自定义接口已保存'),
          ),
        );
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on TimeoutException {
      if (mounted) setState(() => _error = '保存超时，结果尚未确认。请先核对当前配置，再重试。');
    } catch (_) {
      if (mounted) setState(() => _error = '保存失败，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? hint,
    bool secret = false,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextField(
        controller: controller,
        enabled: !_busy,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: onChanged,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    return Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: widget.borderColor),
      ),
      child: ExpansionTile(
        key: ValueKey((connection != null, connection?.protocol)),
        initiallyExpanded: connection != null,
        shape: const Border(),
        collapsedShape: const Border(),
        title: const Text('自定义接口'),
        subtitle: Text(
          connection != null
              ? '正在使用 ${connection.model}'
              : 'OpenAI Chat Completions / Anthropic Messages',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<HaxAiProtocol>(
            initialValue: _protocol,
            decoration: const InputDecoration(
              labelText: '接口协议',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(
                value: HaxAiProtocol.openAiCompletions,
                child: Text('OpenAI Chat Completions'),
              ),
              DropdownMenuItem(
                value: HaxAiProtocol.anthropicMessages,
                child: Text('Anthropic Messages'),
              ),
            ],
            onChanged: _busy
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() {
                      _protocol = value;
                      _key.clear();
                    });
                  },
          ),
          _field(
            'Base URL',
            _baseUrl,
            hint: 'https://example.com/v1',
            onChanged: (_) => _key.clear(),
          ),
          _field('模型 ID', _model),
          _field(
            '此接口的 API Key',
            _key,
            hint: connection == null ? null : '地址和协议不变时可留空',
            secret: true,
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('此模型支持图片输入'),
            onChanged: _busy
                ? null
                : (value) => setState(() => _vision = value),
            value: _vision,
          ),
          const Text('此接口会接收发送的消息和截图。切换接口或模型会开启新对话。'),
          if (_error case final String error)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _busy ? null : () => _apply(reset: false),
                child: Text(_busy ? '保存中…' : '保存并使用'),
              ),
              if (connection != null)
                OutlinedButton(
                  onPressed: _busy ? null : () => _apply(reset: true),
                  child: const Text('切回 DeepSeek'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
