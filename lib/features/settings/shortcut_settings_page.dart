import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../hax_colors.dart';
import '../ai/models/hax_ai_connection.dart';
import '../ai/services/hax_ai_settings_store.dart';
import '../ai/views/widgets/ai_custom_connection_card.dart';
import '../ai/views/widgets/ai_sidebar_settings.dart';
import '../window/panel_chrome.dart';
import '../window/rounded_window.dart';
import 'autostart_service.dart';
import 'shortcut_registration.dart';
import 'shortcut_service.dart';

/// 设置页的分页。
enum SettingsTab {
  /// 快捷键与开机自启动。
  general('通用'),

  /// AI 模型与 API Key。
  ai('AI 功能');

  const SettingsTab(this.label);

  final String label;
}

/// 托盘宿主按需显示的设置窗口：分「通用」「AI 功能」两页。
///
/// 与欢迎页、授权引导共用 `window/panel_chrome.dart` 视觉语言：顶部条整条可拖，
/// 中间是分段切换器，下方是统一描边卡片。
class ShortcutSettingsPage extends StatefulWidget {
  const ShortcutSettingsPage({
    required this.onClose,
    this.initialTab = SettingsTab.general,
    super.key,
  });

  final VoidCallback onClose;

  /// 打开时停在哪一页；欢迎页的「配置 API Key」直接落到 AI 页。
  final SettingsTab initialTab;

  @override
  State<ShortcutSettingsPage> createState() => _ShortcutSettingsPageState();
}

class _ShortcutSettingsPageState extends State<ShortcutSettingsPage> {
  final FocusNode _recordFocusNode = FocusNode(debugLabel: 'shortcut-recorder');

  late SettingsTab _activeTab;
  String? _binding;
  bool _loading = true;
  bool _recording = false;
  bool _saving = false;
  bool _autoLaunch = false;
  bool _autoLaunchLoading = true;
  bool _autoLaunchSaving = false;
  String? _message;
  bool _messageIsError = false;

  HaxAiConnection? _customAiConnection;
  bool _customAiConnectionLoaded = false;
  bool _customAiConnectionLoadFailed = false;
  static Future<void>? _pendingCustomAiWrite;
  final HaxAiSettingsStore _aiSettingsStore = HaxAiSettingsStore();
  final TextEditingController _apiKeyController = TextEditingController();

  /// 偏好读写上限：坏掉的偏好层会让 SharedPreferences 永远不返回（原因见
  /// docs/development-guide.md 6.6），托盘宿主常驻，设置页不能因此一直卡着。
  static const _preferenceTimeout = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    unawaited(_loadBinding());
    unawaited(_loadAutoLaunch());
    unawaited(_loadAiConnection());
    unawaited(_loadApiKey());
  }

  @override
  void dispose() {
    _recordFocusNode.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _loadAiConnection() async {
    if (_customAiConnectionLoadFailed) {
      setState(() => _customAiConnectionLoadFailed = false);
    }
    try {
      final value = await (() async {
        // Reopening the tray window must not read a stale profile while a
        // timed-out write in this process could still land.
        final pending = _pendingCustomAiWrite;
        if (pending != null) {
          try {
            await pending;
          } catch (_) {
            // Reload the persisted profile even if the earlier write failed.
          }
        }
        return _aiSettingsStore.loadCustomConnection();
      })().timeout(_preferenceTimeout);
      if (mounted) {
        setState(() {
          _customAiConnection = value;
          _customAiConnectionLoaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _customAiConnectionLoadFailed = true);
    }
  }

  Future<void> _saveAiConnection(HaxAiConnection? value) async {
    // A Future timeout only releases the UI. Don't enqueue a second write
    // while the first native operation can still commit.
    if (_pendingCustomAiWrite != null) throw TimeoutException('上一笔写入尚未完成');
    final pending = _aiSettingsStore
        .saveCustomConnection(value)
        .then((_) {
          if (mounted) setState(() => _customAiConnection = value);
        })
        .whenComplete(() => _pendingCustomAiWrite = null);
    _pendingCustomAiWrite = pending;
    await pending.timeout(_preferenceTimeout);
  }

  Future<void> _loadApiKey() async {
    try {
      final String apiKey = await _aiSettingsStore.loadApiKey().timeout(
        _preferenceTimeout,
      );
      if (!mounted) return;
      // 用户在异步加载完成前若已手动输入，不要覆盖用户输入。
      if (_apiKeyController.text.isEmpty) {
        _apiKeyController.text = apiKey;
      }
    } on Object catch (error) {
      // 读不到就当还没配置：输入框留空，用户重新填一次即可。
      debugPrint('读取 DeepSeek API Key 失败：$error');
    }
  }

  /// [ApiKeyCard] 的保存回调；失败（含超时）抛出去，原因由卡片显示。
  Future<void> _saveApiKey() async {
    try {
      await _aiSettingsStore
          .saveApiKey(_apiKeyController.text)
          .timeout(_preferenceTimeout);
    } on TimeoutException {
      throw StateError('偏好设置 ${_preferenceTimeout.inSeconds} 秒内没有响应');
    }
  }

  Future<void> _loadBinding() async {
    try {
      final binding = await shortcutService.readBinding();
      if (!mounted) return;
      setState(() {
        _binding = binding;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _message = '读取快捷键失败：$error';
        _messageIsError = true;
      });
    }
  }

  Future<void> _loadAutoLaunch() async {
    try {
      final enabled = await autostartService.isEnabled();
      if (!mounted) return;
      setState(() {
        _autoLaunch = enabled;
        _autoLaunchLoading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _autoLaunchLoading = false;
        _message = '读取开机自启动状态失败：$error';
        _messageIsError = true;
      });
    }
  }

  Future<void> _setAutoLaunch(bool enabled) async {
    if (_autoLaunchSaving) return;
    final previous = _autoLaunch;
    setState(() {
      _autoLaunch = enabled;
      _autoLaunchSaving = true;
      _message = null;
      _messageIsError = false;
    });

    try {
      await autostartService.setEnabled(enabled);
      if (!mounted) return;
      setState(() {
        _autoLaunchSaving = false;
        _message = enabled ? '已启用开机自启动' : '已关闭开机自启动';
        _messageIsError = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _autoLaunch = previous;
        _autoLaunchSaving = false;
        _message = '设置开机自启动失败：$error';
        _messageIsError = true;
      });
    }
  }

  /// 快捷键卡片底部的状态说明。
  ///
  /// 「配置里存着什么」和「系统现在响应什么」可能不是同一个组合（例如注册成功但
  /// 偏好没写成功），这时必须把真正生效的那个组合写出来，不能只显示配置值。
  String _shortcutHelperText(ShortcutRegistrationStatus status) {
    if (_recording) {
      return '请按下新的组合键（如 $_exampleShortcut），按 Esc 取消。';
    }
    final active = shortcutService.activeBinding;
    final configured = shortcutService.configuredBinding;
    if (active != null && configured != null && active != configured) {
      return '系统当前响应 ${bindingDisplayLabel(active)}，'
          '配置里存的是 ${bindingDisplayLabel(configured)}';
    }
    if (active != null && configured == null) {
      // Windows 首次启动是“注册了默认值但没写偏好”（§24.3）。
      return '当前使用内置默认值 ${bindingDisplayLabel(active)}，重新录制后将写入配置。';
    }
    if (status == ShortcutRegistrationStatus.failed) {
      if (Platform.isMacOS) {
        return '系统未接受该组合（可能与其他应用冲突，OSStatus 已写入诊断日志）。';
      }
      if (Platform.isWindows) {
        return '系统未接受该组合（可能与其他应用冲突，Win32 错误码已写入诊断日志）。';
      }
      return '快捷键注册失败，请尝试更换其他组合。';
    }
    return '按下快捷键即可启动全屏框选。';
  }

  String get _modifierHint {
    if (Platform.isMacOS) return '⌘、⌥、⌃ 或 ⇧';
    if (Platform.isWindows) return 'Alt、Ctrl、Win 或 Shift';
    return 'Alt、Ctrl 或 Super';
  }

  /// 自启动开关的说明文案（§36.2）。
  String get _autostartSubtitle {
    if (Platform.isMacOS) return '登录后自动在菜单栏运行';
    if (Platform.isWindows) {
      return '登录 Windows 后自动启动（如被系统禁用，请在任务管理器“启动”页恢复）';
    }
    return '登录 GNOME 后自动在托盘运行';
  }

  String get _exampleShortcut => Platform.isMacOS ? '⌘+⇧+Z' : 'Alt+Shift+Z';

  void _selectTab(SettingsTab tab) {
    if (_activeTab == tab) return;
    setState(() {
      _activeTab = tab;
      if (tab != SettingsTab.general && _recording) {
        _recording = false;
        _message = null;
        _messageIsError = false;
      }
    });
  }

  void _startRecording() {
    setState(() {
      _recording = true;
      _message = null;
      _messageIsError = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _recordFocusNode.requestFocus();
    });
  }

  void _cancelRecording() {
    setState(() {
      _recording = false;
      _message = null;
      _messageIsError = false;
    });
  }

  KeyEventResult _onShortcutKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) {
      return _recording ? KeyEventResult.handled : KeyEventResult.ignored;
    }

    if (!_recording) {
      // 未处于录制状态时，按 Esc 关闭设置窗口（文本输入框聚焦时不拦截）。
      if (event.logicalKey == LogicalKeyboardKey.escape &&
          _activeTab == SettingsTab.general) {
        widget.onClose();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (_saving) {
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _cancelRecording();
      return KeyEventResult.handled;
    }

    final keyName = _bindingKeyName(event.logicalKey);
    if (keyName == null) {
      setState(() {
        _message = '这个按键不能作为快捷键主体，请再按一次';
        _messageIsError = true;
      });
      return KeyEventResult.handled;
    }

    final modifiers = _pressedModifiers();
    if (modifiers.isEmpty) {
      setState(() {
        _message = '快捷键至少需要一个修饰键，例如 $_modifierHint';
        _messageIsError = true;
      });
      return KeyEventResult.handled;
    }

    final binding = '${modifiers.map((item) => item.gsettings).join()}$keyName';
    final label =
        '${modifiers.map((item) => item.label).join('+')}+'
        '${_displayKeyName(event.logicalKey)}';
    unawaited(_saveBinding(binding, label));
    return KeyEventResult.handled;
  }

  /// 设置页显示的“当前快捷键”。
  String? get _displayBinding => _binding ?? shortcutService.activeBinding;

  Future<void> _saveBinding(String binding, String label) async {
    setState(() {
      _saving = true;
      _message = '正在保存：$label';
      _messageIsError = false;
    });

    final result = await shortcutService.saveBinding(binding);
    if (!mounted) return;
    switch (result) {
      case ShortcutActivationSuccess(:final persisted):
        setState(() {
          _binding = binding;
          _recording = false;
          _saving = false;
          _message = persisted
              ? '已将快捷键更新为 $label'
              : '已设置为 $label（本次已生效，但没能保存，重启后会恢复原快捷键）';
          _messageIsError = !persisted;
        });
      case ShortcutActivationFailure(
        :final error,
        :final restoredBinding,
        :final rollbackFailed,
      ):
        setState(() {
          _recording = false;
          _saving = false;
          _messageIsError = true;
          if (rollbackFailed) {
            _message = '新快捷键注册失败，原快捷键也未能恢复，全局快捷键当前不可用：$error';
          } else if (restoredBinding != null) {
            _message =
                '新快捷键注册失败，已恢复原快捷键 '
                '${bindingDisplayLabel(restoredBinding)}：$error';
          } else {
            _message = '注册快捷键失败：$error';
          }
        });
    }
  }

  Future<void> _deleteBinding() async {
    if (_saving || _displayBinding == null) return;
    setState(() {
      _saving = true;
      _message = '正在清除快捷键…';
      _messageIsError = false;
    });

    final cleared = await shortcutService.clearBinding();
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (cleared) {
        _binding = null;
        _message = '快捷键已清除';
        _messageIsError = false;
      } else {
        _message =
            '清除快捷键失败：'
            '${shortcutService.lastError ?? '系统没有释放这个组合'}';
        _messageIsError = true;
      }
    });
  }

  List<_ShortcutModifier> _pressedModifiers() {
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final modifiers = <_ShortcutModifier>[];
    if (pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight)) {
      modifiers.add(_ShortcutModifier.control);
    }
    if (pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight)) {
      modifiers.add(_ShortcutModifier.alt);
    }
    if (pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight)) {
      modifiers.add(_ShortcutModifier.shift);
    }
    if (pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight)) {
      modifiers.add(_ShortcutModifier.superKey);
    }
    return modifiers;
  }

  /// 产出三个平台共用的绑定键名，例如 `z`、`space`、`F5`。
  String? _bindingKeyName(LogicalKeyboardKey key) {
    if (_isModifier(key)) return null;

    final label = key.keyLabel.trim();
    if (label.isEmpty) return null;

    switch (key) {
      case LogicalKeyboardKey.space:
        return 'space';
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        return 'Return';
      case LogicalKeyboardKey.tab:
        return 'Tab';
      case LogicalKeyboardKey.backspace:
        return 'BackSpace';
      case LogicalKeyboardKey.delete:
        return 'Delete';
      case LogicalKeyboardKey.insert:
        return 'Insert';
      case LogicalKeyboardKey.home:
        return 'Home';
      case LogicalKeyboardKey.end:
        return 'End';
      case LogicalKeyboardKey.pageUp:
        return 'Page_Up';
      case LogicalKeyboardKey.pageDown:
        return 'Page_Down';
      case LogicalKeyboardKey.arrowUp:
        return 'Up';
      case LogicalKeyboardKey.arrowDown:
        return 'Down';
      case LogicalKeyboardKey.arrowLeft:
        return 'Left';
      case LogicalKeyboardKey.arrowRight:
        return 'Right';
    }

    if (label.length == 1) return label.toLowerCase();
    if (RegExp(r'^F\d+$', caseSensitive: false).hasMatch(label)) {
      return label.toUpperCase();
    }
    return label.replaceAll(' ', '_');
  }

  bool _isModifier(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight;
  }

  String _displayKeyName(LogicalKeyboardKey key) {
    final label = key.keyLabel.trim();
    if (label.length == 1) return label.toUpperCase();
    return label.isEmpty ? '按键' : label;
  }

  @override
  Widget build(BuildContext context) {
    final accented = haxAccentTheme(Theme.of(context));
    return Theme(
      data: accented,
      child: KeyboardListener(
        focusNode: _recordFocusNode,
        onKeyEvent: _onShortcutKeyEvent,
        child: RoundedWindow(
          child: Scaffold(
            backgroundColor: PanelColors.bg,
            body: PanelAmbientBackdrop(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  PanelHeader(
                    height: 56,
                    title: '设置',
                    center: _SettingsSegmentedControl(
                      activeTab: _activeTab,
                      onChanged: _selectTab,
                    ),
                    onClose: widget.onClose,
                  ),
                  const SizedBox(
                    height: 1,
                    child: ColoredBox(color: PanelColors.hairline),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      child: _activeTab == SettingsTab.general
                          ? _buildGeneralTab()
                          : _buildAiTab(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 「通用」页：截图快捷键与开机自启动。
  Widget _buildGeneralTab() {
    return SingleChildScrollView(
      key: const ValueKey<SettingsTab>(SettingsTab.general),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildShortcutCard(),
          const SizedBox(height: 12),
          _buildAutostartCard(),
          if (_message != null) ...<Widget>[
            const SizedBox(height: 12),
            PanelNote(
              icon: _messageIsError
                  ? Icons.error_outline
                  : Icons.check_circle_outline,
              tone: _messageIsError
                  ? PanelNoteTone.danger
                  : PanelNoteTone.accent,
              text: _message!,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShortcutCard() {
    return ValueListenableBuilder<ShortcutRegistrationStatus>(
      valueListenable: shortcutService.registrationStatus,
      builder: (context, status, _) {
        final PanelStatusTone pillTone = switch (status) {
          ShortcutRegistrationStatus.active => PanelStatusTone.success,
          ShortcutRegistrationStatus.failed => PanelStatusTone.danger,
          _ => PanelStatusTone.muted,
        };
        final String? binding = _displayBinding;
        final String? displayLabel = binding == null
            ? null
            : bindingDisplayLabel(binding);

        return PanelCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const PanelIconBadge(
                    icon: Icons.keyboard_alt_outlined,
                    size: 30,
                    iconSize: 15,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('截图快捷键', style: PanelText.sectionTitle),
                  ),
                  PanelStatusPill(
                    label: shortcutStatusLabel(status),
                    tone: pillTone,
                  ),
                ],
              ),
              const SizedBox(height: 13),
              // 快捷键凹槽：展示当前键帽或进入录制态。
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: PanelColors.surfaceInset,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: _recording
                        ? PanelColors.accent
                        : PanelColors.cardBorder,
                    width: _recording ? 1.2 : 1,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _loading
                          ? const Text('读取中…', style: PanelText.body)
                          : _recording
                          ? Row(
                              children: <Widget>[
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: PanelColors.accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  '请按下新的组合键…',
                                  style: TextStyle(
                                    color: PanelColors.accentText,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            )
                          : displayLabel == null
                          ? const Text('未设置快捷键', style: PanelText.factDetail)
                          : PanelShortcutKeys(label: displayLabel),
                    ),
                    if (!_recording && displayLabel != null)
                      IconButton(
                        tooltip: '清除快捷键',
                        onPressed: _saving ? null : _deleteBinding,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(30, 30),
                          maximumSize: const Size(30, 30),
                          padding: EdgeInsets.zero,
                          foregroundColor: PanelColors.muted,
                        ),
                        icon: const Icon(Icons.close, size: 15),
                      ),
                    const SizedBox(width: 6),
                    _recording
                        ? OutlinedButton(
                            onPressed: _saving ? null : _cancelRecording,
                            style: PanelButtons.secondary.copyWith(
                              minimumSize: const WidgetStatePropertyAll<Size>(
                                Size(0, 32),
                              ),
                              padding: const WidgetStatePropertyAll<EdgeInsets>(
                                EdgeInsets.symmetric(horizontal: 12),
                              ),
                            ),
                            child: const Text('取消'),
                          )
                        : FilledButton(
                            onPressed: _loading || _saving
                                ? null
                                : _startRecording,
                            style: PanelButtons.primary.copyWith(
                              minimumSize: const WidgetStatePropertyAll<Size>(
                                Size(0, 32),
                              ),
                              padding: const WidgetStatePropertyAll<EdgeInsets>(
                                EdgeInsets.symmetric(horizontal: 13),
                              ),
                            ),
                            child: const Text('录制'),
                          ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _shortcutHelperText(status),
                style:
                    status == ShortcutRegistrationStatus.failed && !_recording
                    ? PanelText.factDetail.copyWith(color: PanelColors.danger)
                    : PanelText.factDetail,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAutostartCard() {
    return PanelCard(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      child: Row(
        children: <Widget>[
          const PanelIconBadge(
            icon: Icons.power_settings_new,
            size: 30,
            iconSize: 15,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('开机自启动', style: PanelText.sectionTitle),
                const SizedBox(height: 2),
                Text(_autostartSubtitle, style: PanelText.factDetail),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Transform.scale(
            scale: 0.86,
            child: Switch(
              value: _autoLaunch,
              activeThumbColor: const Color(0xFF101A24),
              activeTrackColor: haxAccent,
              inactiveThumbColor: PanelColors.muted,
              inactiveTrackColor: PanelColors.surfaceInset,
              trackOutlineColor: WidgetStateProperty.resolveWith<Color>(
                (states) => states.contains(WidgetState.selected)
                    ? Colors.transparent
                    : PanelColors.cardBorder,
              ),
              onChanged: _autoLaunchLoading || _autoLaunchSaving
                  ? null
                  : _setAutoLaunch,
            ),
          ),
        ],
      ),
    );
  }

  /// 「AI 功能」页和 AI 面板里的设置共用相同设置卡片，
  /// 测试连接、保存 toast、获取 Key 的入口在两边行为一致。
  Widget _buildAiTab() {
    final connection = _customAiConnection;
    return SingleChildScrollView(
      key: const ValueKey<SettingsTab>(SettingsTab.ai),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            '截图 AI 默认使用 DeepSeek。也可以配置支持图片输入的自定义模型，供新开的 AI 窗口使用。',
            style: PanelText.body,
          ),
          const SizedBox(height: 14),
          AiSidebarSettingsList(
            apiKeyController: _apiKeyController,
            onSaveApiKey: _saveApiKey,
            usingCustomConnection: connection != null,
            customConnectionCard: _customAiConnectionLoaded
                ? AiCustomConnectionCard(
                    connection: connection,
                    margin: const EdgeInsets.only(bottom: 12),
                    backgroundColor: PanelColors.card,
                    borderColor: PanelColors.cardBorder,
                    onSave: _saveAiConnection,
                    onReset: () => _saveAiConnection(null),
                  )
                : Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _customAiConnectionLoadFailed
                        ? Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '无法读取自定义接口设置',
                                  style: PanelText.body,
                                ),
                              ),
                              TextButton(
                                onPressed: _loadAiConnection,
                                child: const Text('重试'),
                              ),
                            ],
                          )
                        : const Text('正在读取自定义接口设置…', style: PanelText.body),
                  ),
            shrinkWrap: true,
            cardMargin: const EdgeInsets.only(bottom: 12),
            cardColor: PanelColors.card,
            cardBorderColor: PanelColors.cardBorder,
          ),
        ],
      ),
    );
  }
}

/// 顶部居中的分段切换胶囊（通用 / AI 功能）。
class _SettingsSegmentedControl extends StatelessWidget {
  const _SettingsSegmentedControl({
    required this.activeTab,
    required this.onChanged,
  });

  final SettingsTab activeTab;
  final ValueChanged<SettingsTab> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: PanelColors.surfaceInset,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: PanelColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final SettingsTab tab in SettingsTab.values)
            _SegmentedItem(
              label: tab.label,
              selected: tab == activeTab,
              onTap: () => onChanged(tab),
            ),
        ],
      ),
    );
  }
}

class _SegmentedItem extends StatefulWidget {
  const _SegmentedItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SegmentedItem> createState() => _SegmentedItemState();
}

class _SegmentedItemState extends State<_SegmentedItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: widget.selected
                ? PanelColors.card
                : _hovered
                ? PanelColors.hover
                : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: widget.selected
                  ? PanelColors.cardBorder
                  : Colors.transparent,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: widget.selected ? PanelColors.title : PanelColors.muted,
              fontSize: 12.5,
              fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              height: 1.2,
            ),
          ),
        ),
      ),
    );
  }
}

enum _ShortcutModifier {
  control('<Control>'),
  alt('<Alt>'),
  shift('<Shift>'),
  superKey('<Super>');

  const _ShortcutModifier(this.gsettings);

  final String gsettings;

  /// 录制时的即时标签（§27）：macOS 上是 Super 的键在 Windows 上叫 Win，
  /// Linux 上仍然叫 Super。
  String get label => switch (this) {
    _ShortcutModifier.control => 'Ctrl',
    _ShortcutModifier.alt => 'Alt',
    _ShortcutModifier.shift => 'Shift',
    _ShortcutModifier.superKey => Platform.isWindows ? 'Win' : 'Super',
  };
}
