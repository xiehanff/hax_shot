import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../models/hax_ai_connection.dart';
import 'ai_colors.dart';

/// Custom provider settings shared by the tray and the chat panel.
class AiCustomConnectionCard extends StatefulWidget {
  const AiCustomConnectionCard({
    super.key,
    required this.connection,
    required this.onSave,
    this.margin = const EdgeInsets.fromLTRB(14, 0, 14, 12),
    this.backgroundColor = AppColors.fillSubtle,
    this.borderColor = AppColors.borderSoft,
  });

  final HaxAiConnection? connection;
  final EdgeInsetsGeometry margin;
  final Color backgroundColor;
  final Color borderColor;
  final Future<void> Function(HaxAiConnection connection) onSave;

  @override
  State<AiCustomConnectionCard> createState() => _AiCustomConnectionCardState();
}

class _AiCustomConnectionCardState extends State<AiCustomConnectionCard> {
  late final _baseUrl = TextEditingController(text: widget.connection?.baseUrl);
  late final _model = TextEditingController(text: widget.connection?.model);
  late final _key = TextEditingController(text: widget.connection?.apiKey);
  bool _obscureKey = true;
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
      _key.text = connection?.apiKey ?? '';
      _obscureKey = true;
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

  Future<void> _apply() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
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
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('模型设置已保存'),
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
        obscureText: secret && _obscureKey,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: onChanged,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          suffixIcon: secret
              ? IconButton(
                  tooltip: _obscureKey ? '显示 API Key' : '隐藏 API Key',
                  onPressed: _busy
                      ? null
                      : () => setState(() => _obscureKey = !_obscureKey),
                  icon: HugeIcon(
                    icon: _obscureKey
                        ? HugeIcons.strokeRoundedViewOffSlash
                        : HugeIcons.strokeRoundedView,
                    size: 20,
                    strokeWidth: 1.5,
                  ),
                )
              : null,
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
        initiallyExpanded: true,
        shape: const Border(),
        collapsedShape: const Border(),
        title: const Text('模型设置'),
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
          const Padding(
            padding: EdgeInsets.only(top: 4, bottom: 6),
            child: Text('接口协议'),
          ),
          DropdownButtonFormField<HaxAiProtocol>(
            isExpanded: true,
            initialValue: _protocol,
            decoration: const InputDecoration(
              hintText: '选择接口协议',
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
                onPressed: _busy ? null : _apply,
                child: Text(_busy ? '保存中…' : '保存并使用'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
