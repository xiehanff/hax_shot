import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:plume_ai_chat/plume_ai_chat.dart'
    show DeepSeekBackend, DeepSeekBackendException;
import 'package:url_launcher/url_launcher.dart';

import '../../../../hax_colors.dart';
import '../../services/deepseek_connectivity.dart';
import 'ai_colors.dart';

class AiSidebarSettingsHeader extends StatelessWidget {
  const AiSidebarSettingsHeader({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: onBack,
            tooltip: '返回',
            style: IconButton.styleFrom(
              minimumSize: const Size(30, 30),
              maximumSize: const Size(30, 30),
              padding: EdgeInsets.zero,
              foregroundColor: AppColors.textSecondary,
            ),
            icon: const HugeIcon(
              icon: HugeIcons.strokeRoundedArrowLeft01,
              size: 16,
              strokeWidth: 1.5,
            ),
          ),
          const SizedBox(width: 4),
          const Text(
            '设置',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// AI 设置列表：模型信息 + API Key。
///
/// AI 面板的设置页和托盘「设置 → AI 功能」共用这一份，两个入口的行为才不会漂移。
class AiSidebarSettingsList extends StatelessWidget {
  const AiSidebarSettingsList({
    super.key,
    required this.apiKeyController,
    this.onApiKeyChanged,
    required this.onSaveApiKey,
    this.customConnectionCard,
    this.usingCustomConnection = false,
    this.shrinkWrap = false,
    this.cardMargin = const EdgeInsets.fromLTRB(14, 0, 14, 12),
    this.cardColor = AppColors.fillSubtle,
    this.cardBorderColor = AppColors.borderSoft,
  });

  final TextEditingController apiKeyController;

  /// 输入框内容变化（AI 面板用它把值同步进服务状态）；宿主设置页不需要即时同步。
  final ValueChanged<String>? onApiKeyChanged;
  final Future<void> Function() onSaveApiKey;

  final Widget? customConnectionCard;
  final bool usingCustomConnection;

  /// 在有限高度容器内使用时置 true。
  final bool shrinkWrap;

  /// 卡片外边距：AI 侧边栏默认带左右 14px，嵌入托盘设置页时可去掉避免双重缩进。
  final EdgeInsetsGeometry cardMargin;

  /// 卡片底色与描边，默认沿用 AI 面板调色板；托盘设置页可传入 `PanelColors` 保持统一。
  final Color cardColor;
  final Color cardBorderColor;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: shrinkWrap
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(0, 0, 0, 18),
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      children: <Widget>[
        if (customConnectionCard case final Widget card) card,
        if (!usingCustomConnection)
          _ModelInfoCard(
            margin: cardMargin,
            backgroundColor: cardColor,
            borderColor: cardBorderColor,
          ),
        ApiKeyCard(
          title: 'DeepSeek API Key',
          hintText: 'sk-...',
          controller: apiKeyController,
          onChanged: onApiKeyChanged,
          onSave: onSaveApiKey,
          margin: cardMargin,
          backgroundColor: cardColor,
          borderColor: cardBorderColor,
        ),
      ],
    );
  }
}

class _ModelInfoCard extends StatelessWidget {
  const _ModelInfoCard({
    required this.margin,
    required this.backgroundColor,
    required this.borderColor,
  });

  final EdgeInsetsGeometry margin;
  final Color backgroundColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    const String modelId = DeepSeekBackend.defaultModel;
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: <Widget>[
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '当前 AI 模型',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'DeepSeek Flash',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.fieldBg,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: borderColor),
            ),
            child: const Text(
              modelId,
              style: TextStyle(
                fontFamily: 'GoogleSansMono',
                color: AppColors.accentBright,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// DeepSeek API Key 卡片：输入、测试连接、保存。
///
/// 测试连接走真实对话的同一条链路（见 [DeepSeekConnectivity]），结果直接显示在
/// 按钮下方：成功写耗时，失败写原因——原因可能较长，toast 一闪而过不够看。
/// 保存成功才用 toast。
class ApiKeyCard extends StatefulWidget {
  const ApiKeyCard({
    super.key,
    required this.title,
    required this.hintText,
    required this.controller,
    this.onChanged,
    required this.onSave,
    this.margin = const EdgeInsets.fromLTRB(14, 0, 14, 12),
    this.backgroundColor = AppColors.fillSubtle,
    this.borderColor = AppColors.borderSoft,
  });

  final String title;
  final String hintText;
  final TextEditingController controller;

  /// 输入框内容变化（AI 面板用它把值同步进服务状态）；不需要即时同步时可以不传。
  final ValueChanged<String>? onChanged;

  /// 保存。正常返回即视为成功（卡片弹 toast）；失败要抛异常，原因显示在卡片里。
  final Future<void> Function() onSave;
  final EdgeInsetsGeometry margin;
  final Color backgroundColor;
  final Color borderColor;

  @override
  State<ApiKeyCard> createState() => _ApiKeyCardState();
}

class _ApiKeyCardState extends State<ApiKeyCard> {
  bool _obscure = true;
  bool _saving = false;
  bool _testing = false;

  /// 防止「测试中修改输入框 → 旧测试返回覆盖新状态」的竞态。
  int _testGeneration = 0;

  /// 「测试连接」或保存的结果；输入框一有变化就清掉（旧 Key 的结论不再作数）。
  ({String message, bool ok})? _status;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onSave();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('API Key 已保存'),
          ),
        );
    } on Object catch (error) {
      _setStatus(ok: false, message: '保存失败：$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testConnection() async {
    if (_testing) return;
    // 测输入框里**当前**的值：用户可以先测再保存，不必把没验证过的 Key 写进去。
    final String apiKey = widget.controller.text.trim();
    if (apiKey.isEmpty) {
      _setStatus(ok: false, message: '请先填写 API Key');
      return;
    }
    final int generation = ++_testGeneration;
    setState(() {
      _testing = true;
      _status = null;
    });
    try {
      final Duration elapsed = await DeepSeekConnectivity.probe(apiKey);
      if (generation != _testGeneration) return;
      _setStatus(ok: true, message: '连接成功，耗时 ${elapsed.inMilliseconds} ms');
    } on Object catch (error) {
      if (generation != _testGeneration) return;
      _setStatus(ok: false, message: '连接失败：${_describeFailure(error)}');
    } finally {
      if (mounted && generation == _testGeneration) {
        setState(() => _testing = false);
      }
    }
  }

  String _describeFailure(Object error) => switch (error) {
    // 后端把「发请求」阶段的异常都包成 DeepSeekBackendException；这个超时是
    // probe 自己等第一个流事件时触发的，需要翻成用户看得懂的话。
    TimeoutException() =>
      '${DeepSeekConnectivity.timeout.inSeconds} 秒内没有收到 DeepSeek 的响应',
    DeepSeekBackendException(:final message) => message,
    _ => '$error',
  };

  void _setStatus({required bool ok, required String message}) {
    if (!mounted) return;
    setState(() => _status = (ok: ok, message: message));
  }

  @override
  Widget build(BuildContext context) {
    final ({String message, bool ok})? status = _status;
    return Container(
      margin: widget.margin,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: widget.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _ApiKeyPageLink(
                onOpenFailed: (_) => _setStatus(
                  ok: false,
                  message: '打不开浏览器，请手动访问 platform.deepseek.com 创建 API Key',
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          TextField(
            controller: widget.controller,
            onChanged: (String value) {
              widget.onChanged?.call(value);
              _testGeneration++;
              setState(() {
                _status = null;
                _testing = false;
              });
            },
            obscureText: _obscure,
            style: const TextStyle(
              fontFamily: 'GoogleSansMono',
              color: AppColors.textPrimary,
              fontSize: 12.5,
            ),
            decoration: InputDecoration(
              hintText: widget.hintText,
              hintStyle: const TextStyle(
                fontFamily: 'GoogleSansMono',
                color: AppColors.textHint,
                fontSize: 12.5,
              ),
              filled: true,
              fillColor: AppColors.fieldBg,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: widget.borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: widget.borderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppColors.borderFocused),
              ),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                tooltip: _obscure ? '显示' : '隐藏',
                icon: HugeIcon(
                  icon: _obscure
                      ? HugeIcons.strokeRoundedViewOffSlash
                      : HugeIcons.strokeRoundedView,
                  size: 16,
                  strokeWidth: 1.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testing ? null : _testConnection,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    backgroundColor: AppColors.fieldBg,
                    minimumSize: const Size(0, 38),
                    side: BorderSide(color: widget.borderColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  icon: _testing
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : HugeIcon(
                          icon: HugeIcons.strokeRoundedPlug01,
                          size: 15,
                          strokeWidth: 1.5,
                        ),
                  label: Text(_testing ? '测试中…' : '测试连接'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: haxAccent,
                    foregroundColor: const Color(0xFF101A24),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(_saving ? '保存中…' : '保存'),
                ),
              ),
            ],
          ),
          if (status != null) ...<Widget>[
            const SizedBox(height: 11),
            _ApiKeyStatus(ok: status.ok, message: status.message),
          ],
        ],
      ),
    );
  }
}

/// 测试连接 / 保存的结果行：成功翡翠绿，失败偏红。
class _ApiKeyStatus extends StatelessWidget {
  const _ApiKeyStatus({required this.ok, required this.message});

  final bool ok;
  final String message;

  @override
  Widget build(BuildContext context) {
    final Color color = ok ? AppColors.success : AppColors.danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: HugeIcon(
              icon: ok
                  ? HugeIcons.strokeRoundedCheckmarkCircle02
                  : HugeIcons.strokeRoundedAlertCircle,
              color: color,
              size: 14,
              strokeWidth: 1.6,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontSize: 12, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// 「获取 API Key」外链：第一次用的人不一定知道去哪拿 Key。
class _ApiKeyPageLink extends StatelessWidget {
  const _ApiKeyPageLink({required this.onOpenFailed});

  /// 打不开浏览器时把原因交给卡片显示。
  final void Function(Object error) onOpenFailed;

  static final Uri _page = Uri.parse('https://platform.deepseek.com/api_keys');

  Future<void> _open() async {
    try {
      final bool opened = await launchUrl(
        _page,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        onOpenFailed('launchUrl returned false');
      }
    } on Object catch (error) {
      onOpenFailed(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _open,
        child: Padding(
          // 链接本身只有 12px 高，补一点内边距才好点。
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '获取 API Key',
                style: TextStyle(
                  color: AppColors.accentBright,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 3),
              HugeIcon(
                icon: HugeIcons.strokeRoundedArrowUpRight01,
                size: 13,
                strokeWidth: 1.5,
                color: AppColors.accentBright,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
