import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'features/ai/controllers/hax_ai_controller.dart';
import 'models/hax_ai_action.dart';
import 'features/ai/services/hax_ai_service.dart';
import 'features/ai/services/hax_ai_settings_store.dart';
import 'features/ai/views/ai_page.dart';
import 'features/app/hard_exit.dart';
import 'features/app/single_instance_guard.dart';
import 'features/capture/capture_launcher.dart';
import 'features/capture/capture_overlay_window.dart';
import 'features/capture/capture_page.dart';
import 'features/capture/capture_permission_guide.dart';
import 'features/capture/capture_request_channel.dart';
import 'features/diagnostics/app_lifecycle_bridge.dart';
import 'features/diagnostics/diagnostic_events.dart';
import 'features/diagnostics/diagnostic_log.dart';
import 'features/onboarding/first_run_guide.dart';
import 'features/onboarding/first_run_onboarding.dart';
import 'features/settings/screen_capture_permission.dart';
import 'features/settings/shortcut_registration.dart';
import 'features/settings/shortcut_service.dart';
import 'features/settings/shortcut_settings_page.dart';
import 'features/window/window_visibility.dart';
import 'hax_colors.dart';

import 'native/native_bridge.dart';

class HaxShotApp extends StatefulWidget {
  const HaxShotApp({
    required this.captureMode,
    this.targetDisplay,
    this.debugAiPanel = false,
    this.requestId,
    super.key,
  });

  final bool captureMode;

  /// `--display <id>`：主浮层要落在哪块显示器（重启抓屏进程时原样带上）。
  final int? targetDisplay;

  /// `--request-id`：本次截图请求 id，用于把宿主 / 子进程的诊断日志串起来。
  final String? requestId;

  /// debug 构建的 `--capture --debug-ai`：不抓屏，直接把窗口显示成 AI 面板。
  final bool debugAiPanel;

  @override
  State<HaxShotApp> createState() => _HaxShotAppState();
}

class _HaxShotAppState extends State<HaxShotApp> with WindowListener {
  // 宽度沿用 Plume 的侧栏比例（456 = 6px 把手 + 320 侧栏的观感），高度刻意留矮
  // 一点，别占满整块屏。
  //
  // 同时也是聊天窗口的**最小尺寸**：允许用户拖边缘改大，但不允许比默认尺寸更小
  //（见 _configureAiWindow）。
  static const Size _aiWindowSize = Size(456, 680);

  HaxAiController? _aiController;
  Future<void>? _aiInitialization;
  bool _showAiPage = false;
  bool _allowClose = false;

  @override
  void initState() {
    super.initState();
    if (!widget.captureMode) return;

    final service = HaxAiService(settingsStore: HaxAiSettingsStore());
    // 控制器由本 State 显式拥有（不经 GetX registry），dispose 时自己销毁。
    _aiController = HaxAiController(service: service);
    _aiInitialization = _initializeAi(service);
    windowManager.addListener(this);
    unawaited(windowManager.setPreventClose(true));
    if (widget.debugAiPanel) {
      // UI 调试：不经过抓屏/浮层，直接把窗口配成 AI 面板的尺寸并显示。
      _showAiPage = true;
      unawaited(_presentDebugAiWindow());
    }
  }

  /// 调试用：把“抓屏前的小窗口”直接改成 AI 面板尺寸并显示。
  ///
  /// 正式流程里的窗口尺寸切换在 [_handleAiAction]（先退出浮层再改尺寸）；
  /// 这里窗口从没进过浮层，所以不需要 exitOverlay / setAlwaysOnTop。
  Future<void> _presentDebugAiWindow() async {
    try {
      await _configureAiWindow();
    } on Object catch (error) {
      debugPrint('打开 AI 面板调试窗口失败：$error');
    }
  }

  /// 把窗口配成 AI 面板尺寸并显示。
  ///
  /// debug 入口与正式入口（[_handleAiAction]）共用同一套尺寸/时序；调用方
  /// 负责前置条件与异常处理，这里不吞异常。
  Future<void> _configureAiWindow() async {
    await WidgetsBinding.instance.endOfFrame;
    // 聊天窗口允许拖边缘改大小，但最小就是默认尺寸：默认尺寸是「顶部条 + 消息列表 +
    // 输入栏」刚好放得下的布局，再小就没法用了。
    //
    // 可缩放不能省：macOS 的 styleMask 由 Runner 自己整块赋值
    //（CaptureOverlayWindow.applyPanelAppearance 里是 [.titled, .fullSizeContentView]），
    // 里面没有 .resizable，不插进去的话拖边缘完全没反应。走原生入口是因为插完还得
    // 再藏一遍系统红黄绿按钮（见 enableResizablePanel）。
    // 全屏浮层不受影响：becomeOverlay() 会把 styleMask 换成 [.borderless]。
    await CaptureOverlayWindow.instance.enableResizablePanel();
    // minSize 和 setSize 在 window_manager 里都是窗口 frame，两者取同一个值，
    // 所以“能拖到的下限”正好是默认尺寸。
    await windowManager.setMinimumSize(_aiWindowSize);
    await windowManager.setSize(_aiWindowSize);
    await windowManager.center();
    // 聊天没有 Dock/任务栏入口，失焦后被其他应用盖住就很难找回；显示前固定置顶。
    await windowManager.setAlwaysOnTop(true);
    await showWindow();
    await windowManager.focus();
  }

  Future<void> _initializeAi(HaxAiService service) async {
    try {
      await service.init();
    } on Object catch (error) {
      debugPrint('AI 服务初始化失败：$error');
    }
  }

  @override
  void dispose() {
    if (widget.captureMode) {
      windowManager.removeListener(this);
      _aiController?.dispose();
    }
    super.dispose();
  }

  Future<void> _handleAiAction(HaxAiAction action, Uint8List pngBytes) async {
    final controller = _aiController;
    if (controller == null || _showAiPage) return;

    try {
      // HaxAiController also starts this initialization in onInit. Waiting on
      // the shared service future here prevents an action from observing the
      // initial loading state and losing its screenshot request.
      await _aiInitialization;

      // 先退出浮层状态（层级、collectionBehavior、全屏），再改成 AI 面板的尺寸。
      // 顺序反了的话，一旦 setSize 失败，窗口会停在“全屏 + .screenSaver 层级”，
      // 菜单栏点不到、Esc 也退不出去，整台电脑就没法用了。
      await CaptureOverlayWindow.instance.exitOverlay();
      // 窗口已从 `.screenSaver` 浮层退成普通面板，不再占用捕获独占权；此后用户
      // 可以再次按快捷键开启新的截图，而当前 AI 会话继续保留。
      SingleInstanceGuard.releaseCapture();
      // Windows 的浮层不混用插件全屏/层级/最大化：exitOverlay 已经把 style / rect /
      // topmost 恢复成进入前的快照，再跑这三个写入会把桥刚恢复好的状态再改一遍
      //（§14.5 / 评审 7）。注意 `setAlwaysOnTop(false)` 与 `unmaximize()` 同样会无条件
      // 写 HWND（清 WS_EX_TOPMOST / 改窗口 rect），不是 Windows 上的必要步骤：
      // 后面 `_configureAiWindow()` 会按 AI 面板尺寸重新 setSize/center。
      // macOS / Linux 维持原语义。
      if (!Platform.isWindows) {
        await windowManager.setFullScreen(false);
        await windowManager.setAlwaysOnTop(false);
        await windowManager.unmaximize();
      }

      if (!mounted) return;
      // Replace the wide capture toolbar before resizing. On GTK the current
      // child can contribute a minimum width while setSize is processed.
      setState(() => _showAiPage = true);
      await _configureAiWindow();
      unawaited(_sendAiRequest(controller, action, pngBytes));
    } on Object catch (error) {
      // 尤其不能吞掉 exitOverlay 失败：调用方需要恢复截图交互并提示错误，捕获锁
      // 也会因为异常发生在 releaseCapture 之前而继续持有，避免叠出第二层浮层。
      debugPrint('打开 AI 面板失败：$error');
      rethrow;
    }
  }

  Future<void> _sendAiRequest(
    HaxAiController controller,
    HaxAiAction action,
    Uint8List pngBytes,
  ) async {
    try {
      await controller.sendScreenshotAction(action: action, pngBytes: pngBytes);
    } on Object catch (error) {
      debugPrint('AI 请求失败：$error');
    }
  }

  Future<void> _closeCaptureProcess() async {
    if (_allowClose) return;
    _allowClose = true;
    // 给请求文件写一个终态，这样 capture_requests/ 里不会只留下“开始过”的记录，
    // 后面查“这次截图最后怎么了”不用猜。
    final requestId = widget.requestId;
    if (requestId != null) {
      CaptureRequestChannel.instance.writeStateSync(
        requestId,
        CaptureRequestChannel.stateFinished,
      );
      DiagnosticLogService.instance.log(
        DiagnosticEvent.captureFinished,
        requestId: requestId,
      );
    }
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } finally {
      exitProcessNow();
    }
  }

  @override
  void onWindowClose() {
    unawaited(_closeCaptureProcess());
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'HaxShot',
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          // 主题色统一灰蓝，别再回姜黄/浅蓝（见 lib/hax_colors.dart）。
          seedColor: haxAccent,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: widget.captureMode ? _buildCaptureHost() : const TrayHostPage(),
    );
  }

  Widget _buildCaptureHost() {
    final HaxAiController? controller = _aiController;
    if (_showAiPage && controller != null) {
      return AiPage(controller: controller, onClose: _closeCaptureProcess);
    }
    return CapturePage(
      onAiAction: _handleAiAction,
      targetDisplay: widget.targetDisplay,
      requestId: widget.requestId,
    );
  }
}

class TrayHostPage extends StatefulWidget {
  const TrayHostPage({super.key});

  @override
  State<TrayHostPage> createState() => _TrayHostPageState();
}

/// 托盘图标：Windows 的 tray_manager 用 `LoadImage(IMAGE_ICON)` 读取，必须是 .ico；
/// macOS / Linux 都用应用图标 `hax_shot.png`（同一张彩色图）。
String get trayIconAsset => Platform.isWindows
    ? 'assets/icons/hax_shot.ico'
    : 'assets/icons/hax_shot.png';

class _TrayHostPageState extends State<TrayHostPage>
    with TrayListener, WindowListener, WidgetsBindingObserver {
  bool _allowClose = false;
  bool _showShortcutSettings = false;
  bool _showPermissionGuide = false;
  String? _permissionGuideMessage;

  /// 设置页停在哪个分页：托盘菜单进「通用」，欢迎页的「配置 API Key」进「AI 功能」。
  SettingsTab _settingsTab = SettingsTab.general;

  /// 首次启动的欢迎页：托盘/菜单栏应用启动后屏幕上什么都不出现，
  /// 新用户很容易以为没启动（hax_pick 用一次性标记做同样的提示）。
  bool _showFirstRunGuide = false;
  String _firstRunShortcutLabel = '';

  final DiagnosticLogService _diag = DiagnosticLogService.instance;

  /// 截图触发链的唯一入口（快捷键和托盘菜单共用）。
  final CaptureLauncher _captureLauncher = CaptureLauncher();

  /// 托盘菜单是否已经建好；建好之前快捷键状态变化不需要刷新菜单。
  bool _trayReady = false;

  StreamSubscription<String>? _lifecycleEvents;

  @override
  void initState() {
    super.initState();
    trayManager.addListener(this);
    windowManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    // 托盘宿主是常驻进程：全局快捷键在睡眠/唤醒、锁屏/解锁后可能失效，
    // 需要原生生命周期事件把它重新注册回来（见 app_lifecycle_bridge.dart）。
    AppLifecycleBridge.instance.attach();
    _lifecycleEvents = AppLifecycleBridge.instance.events.listen(
      (event) => unawaited(_recoverShortcut(event)),
    );
    shortcutService.registrationStatus.addListener(
      _handleShortcutStatusChanged,
    );
    // 清掉上一次运行留下的请求文件（正在执行的请求刚写过，不会被删）。
    try {
      CaptureRequestChannel.instance.cleanupExpired();
    } on Object catch (error) {
      debugPrint('清理截图请求文件失败：$error');
    }
    unawaited(_initializeDesktopIntegration());
  }

  @override
  void dispose() {
    trayManager.removeListener(this);
    windowManager.removeListener(this);
    WidgetsBinding.instance.removeObserver(this);
    shortcutService.registrationStatus.removeListener(
      _handleShortcutStatusChanged,
    );
    unawaited(_lifecycleEvents?.cancel());
    unawaited(trayManager.destroy());
    super.dispose();
  }

  /// Desktop Host 的每一步都有自己的错误边界：窗口、快捷键、托盘、欢迎页互不阻断。
  ///
  /// **快捷键排在托盘前面**：错误隔离不等于卡死隔离。托盘步骤要摸 AppKit 的 status
  /// item，一旦它挂住（拿不到临时 frame、AppIndicator 缺失、Plugin 卡在原生调用里），
  /// 排在后面的快捷键注册就根本不会执行——那正是「按了没反应」的成因之一。HaxShot
  /// 是截图工具：**快捷键可用 > 菜单栏显示快捷键文字**，托盘菜单可以晚一拍显示状态。
  ///
  /// `--capture` 进程（调试时用）也会走到这里，但它的窗口在 main() 里已经配好，
  /// 这里的 window 步骤是幂等的。
  Future<void> _initializeDesktopIntegration() async {
    _diag.log(DiagnosticEvent.desktopInitStart);
    await _initializeWindowSafely();
    await _initializeShortcutSafely();
    await _initializeTraySafely();
    await _initializeWelcomeSafely();
    _diag.log(DiagnosticEvent.desktopInitComplete);
  }

  Future<void> _initializeWindowSafely() async {
    try {
      await windowManager.setPreventClose(true);
      await windowManager.hide();
      // window_manager 在 runApp 前已经把原生窗口藏起来了，但 Flutter 首帧之前
      // AppKit 的菜单栏布局还没稳定。此时创建 status item 偶尔会先拿到临时 frame，
      // 图标要等下一次窗口活动（例如快捷键截图）才出现；等首帧后再创建可避免这个竞态。
      await WidgetsBinding.instance.endOfFrame;
    } on Object catch (error) {
      _diag.log(
        DiagnosticEvent.windowInitFailed,
        level: LogLevel.error,
        errorCode: DiagnosticErrorCode.windowInitFailed,
        message: '$error',
      );
    }
  }

  Future<void> _initializeTraySafely() async {
    _diag.log(DiagnosticEvent.trayInitStart);
    try {
      // 不要传 isTemplate: true：那是单色遮罩模式，会把应用图标渲染成纯色剪影。
      // 菜单标签只用内存里的注册状态（activeBinding / configuredBinding），
      // 这里**不读** SharedPreferences：启动关键路径上任何一次无上限的原生读写都可能
      // 把后面的步骤永久挡住（见 MacosShortcutService._preferences 的注释）。
      await trayManager.setIcon(trayIconAsset);
      await trayManager.setContextMenu(_buildTrayMenu());
      _trayReady = true;
      _diag.log(DiagnosticEvent.trayInitSuccess);
    } on Object catch (error) {
      // 缺 AppIndicator 扩展、status item 建不出来都不影响截图：
      // 快捷键注册在 _initializeShortcutSafely() 里独立进行。
      _diag.log(
        DiagnosticEvent.trayInitFailed,
        level: LogLevel.error,
        errorCode: DiagnosticErrorCode.trayInitFailed,
        message: '$error',
      );
    }
  }

  Future<void> _initializeShortcutSafely() async {
    try {
      await shortcutService.activate(
        onTriggered: () =>
            unawaited(_startCapture(source: CaptureTriggerSource.shortcut)),
      );
    } on Object catch (error) {
      // activate() 设计上不抛异常；真抛了也只是一个模块失败，不能阻断托盘/欢迎页。
      _diag.log(
        DiagnosticEvent.shortcutRegisterFailed,
        level: LogLevel.error,
        errorCode: DiagnosticErrorCode.shortcutRegisterFailed,
        message: '$error',
      );
    }
    // 托盘菜单在这之后才建（见 _initializeDesktopIntegration 的顺序），
    // 所以这里不需要刷新；之后的状态变化由 registrationStatus 的 listener 负责。
  }

  Future<void> _initializeWelcomeSafely() async {
    try {
      // 欢迎页最后：即使它失败，图标、菜单和快捷键也已经在上面就绪。
      await _presentFirstRunGuideIfNeeded();
    } on Object catch (error) {
      _diag.log(
        DiagnosticEvent.welcomeInitFailed,
        level: LogLevel.error,
        errorCode: DiagnosticErrorCode.welcomeInitFailed,
        message: '$error',
      );
    }
  }

  void _handleShortcutStatusChanged() {
    unawaited(_refreshTrayMenu());
  }

  Future<void> _refreshTrayMenu() async {
    if (!_trayReady) return;
    try {
      await trayManager.setContextMenu(_buildTrayMenu());
    } on Object catch (error) {
      debugPrint('刷新托盘菜单失败：$error');
    }
  }

  /// 托盘菜单里那行只读的快捷键状态。
  ///
  /// 显示的是 [ShortcutService.activeBinding]（**系统现在真的会响应哪个组合**），
  /// 而不是偏好设置里的值：写偏好失败时两者会不一致，拿配置当“当前快捷键”会误导人。
  String get _shortcutMenuLabel {
    final status = shortcutService.registrationStatus.value;
    final active = shortcutService.activeBinding;
    final configured = shortcutService.configuredBinding;

    if (active == null) {
      if (configured == null) {
        return status == ShortcutRegistrationStatus.failed
            ? '快捷键：注册失败'
            : '快捷键：未设置';
      }
      return '快捷键：${bindingDisplayLabel(configured)}'
          '（${shortcutStatusLabel(status)}）';
    }

    final label =
        '快捷键：${bindingDisplayLabel(active)}（${shortcutStatusLabel(status)}）';
    if (configured != null && configured != active) {
      // 注册成功但没写进偏好：本次可用，重启会变回配置里的那个。
      return '$label 配置为 ${bindingDisplayLabel(configured)}';
    }
    return label;
  }

  Menu _buildTrayMenu() {
    return Menu(
      items: [
        MenuItem(
          key: 'capture',
          label: '立即截屏',
          onClick: (_) =>
              unawaited(_startCapture(source: CaptureTriggerSource.trayMenu)),
        ),
        MenuItem(
          key: 'shortcut_status',
          label: _shortcutMenuLabel,
          disabled: true,
        ),
        MenuItem(
          key: 'change_shortcut',
          label: '设置',
          onClick: (_) => unawaited(_openShortcutSettings()),
        ),
        // UI 调试入口：debug 构建里把每个界面都单独列出来，不用真的截图/
        // 等授权就能直接打开。发布版不出现。
        if (kDebugMode) ...[
          MenuItem.separator(),
          MenuItem(
            key: 'debug_welcome',
            label: '调试：欢迎页',
            onClick: (_) => unawaited(_presentFirstRunGuide()),
          ),
          MenuItem(
            key: 'debug_shortcut_settings',
            label: '调试：设置',
            onClick: (_) => unawaited(_openShortcutSettings()),
          ),
          MenuItem(
            key: 'debug_permission_guide',
            label: '调试：权限引导',
            onClick: (_) => unawaited(_openPermissionGuide()),
          ),
          MenuItem(
            key: 'debug_capture_overlay',
            label: '调试：截图浮层',
            onClick: (_) =>
                unawaited(_startCapture(source: CaptureTriggerSource.trayMenu)),
          ),
          MenuItem(
            key: 'debug_ai_panel',
            label: '调试：AI 对话窗口',
            onClick: (_) => unawaited(_openAiPanel()),
          ),
        ],
        MenuItem.separator(),
        MenuItem(
          key: 'exit_app',
          label: '退出',
          onClick: (_) => unawaited(_quit()),
        ),
      ],
    );
  }

  /// 唤醒类事件发生后补做重注册的延迟梯度（详见 [_recoverShortcut]）。
  static const _wakeReactivateRetryDelays = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 6),
  ];

  /// 系统恢复（前台 / 唤醒 / 解锁）后把全局快捷键重新注册回来。
  ///
  /// 统一走 [ShortcutService.reactivate]：它幂等、自己 single-flight，还有 1s 合并
  /// 窗口——唤醒那一刻常常连着收到 wake / resume / unlock 好几个事件，直接重复
  /// register 会叠出重复 handler 和泄漏的 Carbon token。
  ///
  /// 唤醒/解锁还要**多试几次**。实测（显示器睡眠 + 唤醒）：
  /// - 热键会停止投递，但 Carbon 仍认为它注册着（重复注册返回 eventHotKeyExistsErr），
  ///   我们的 handler 引用也还活着；
  /// - 只重装 handler 完全没用，唯一的办法是真正注销 + 重新注册（重新把热键绑到当前的
  ///   事件投递目标上）；
  /// - 而这一次重注册什么时候能生效取决于系统侧何时恢复：实测唤醒后 3s 那次没救回来，
  ///   稍后再做一次就好了。
  ///
  /// 所以这里不是“试一次就放弃”，而是排一个梯度补做。重启进程当然也能恢复（新进程一定
  /// 正常），但为了一个偶发失效去杀掉用户的托盘宿主太重，梯度重注册的成本可以忽略。
  ///
  /// Windows 只做“resumed 后重注册一次”（§28）：那条补做梯度是专门给 Carbon
  /// 实测行为写的，Windows 上没有任何实测支持；而且隐藏的托盘宿主**不保证**每次睡眠
  /// 都收到 `resumed`，所以这里不是“睡眠恢复的完整保证”。真失效了再另开 native
  /// session/power 事件桥，不在本轮提前上（托盘图标的重建已经有 tray_manager 自己的
  /// WM_POWERBROADCAST 逻辑，不要再造一套）。
  Future<void> _recoverShortcut(String event) async {
    if (!Platform.isMacOS && !Platform.isWindows) return;
    _diag.log(event);
    await _reactivateShortcut();

    if (!Platform.isMacOS) return;
    if (!_isWakeLikeEvent(event)) return;
    for (final Duration delay in _wakeReactivateRetryDelays) {
      await Future<void>.delayed(delay);
      if (!mounted) return;
      await _reactivateShortcut();
    }
  }

  /// 需要补重试的事件：睡眠唤醒 / 解锁 / 会话切换。`app_resumed` 太频繁，不排梯度。
  bool _isWakeLikeEvent(String event) =>
      event == DiagnosticEvent.macosWake ||
      event == DiagnosticEvent.macosUnlock ||
      event == DiagnosticEvent.macosSessionActive;

  Future<void> _reactivateShortcut() async {
    try {
      await shortcutService.reactivate();
    } on Object catch (error) {
      _diag.log(
        DiagnosticEvent.shortcutReactivateFailed,
        level: LogLevel.error,
        errorCode: DiagnosticErrorCode.shortcutReactivateFailed,
        message: '$error',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_recoverShortcut(DiagnosticEvent.appResumed));
    }
  }

  /// 首次启动弹一次欢迎窗口，说明图标在哪、快捷键是什么。
  Future<void> _presentFirstRunGuideIfNeeded() async {
    if (await FirstRunOnboarding.instance.hasSeen()) return;

    // 展示时就记下来，避免用户刚看到就退出、下次启动又弹一次。
    await FirstRunOnboarding.instance.markSeen();
    await _presentFirstRunGuide();
  }

  /// 显示欢迎页。调试入口也会调它，但不会写“已看过”标记。
  Future<void> _presentFirstRunGuide() async {
    // Windows 首次启动只注册默认值、不写偏好（§24.3），所以偏好读不到时要回退到
    // 真正注册着的那个组合，否则欢迎页会告诉用户“未设置”而快捷键其实可用。
    final binding =
        await shortcutService.readBinding() ?? shortcutService.activeBinding;
    if (!mounted) return;

    setState(() {
      _firstRunShortcutLabel = binding == null
          ? ''
          : bindingDisplayLabel(binding);
      _showFirstRunGuide = true;
      _showShortcutSettings = false;
      _showPermissionGuide = false;
    });
    // 精简版开场布局：520×520 在三平台都能一屏放满且不裁底。
    await windowManager.setSize(const Size(520, 520));
    await windowManager.center();
    await showWindow();
    await windowManager.focus();
  }

  Future<void> _closeFirstRunGuide() async {
    if (mounted) setState(() => _showFirstRunGuide = false);
    await windowManager.hide();
  }

  Future<void> _openSettingsFromFirstRunGuide() async {
    if (mounted) setState(() => _showFirstRunGuide = false);
    // 欢迎页的主按钮是「配置 API Key」：直接落到设置的「AI 功能」页。
    await _openShortcutSettings(tab: SettingsTab.ai);
  }

  Future<void> _startCapture({
    CaptureTriggerSource source = CaptureTriggerSource.trayMenu,
  }) async {
    // 菜单和全局快捷键共用这一条链路：requestId → 起子进程 → 等 ACK → 记日志。
    final result = await _captureLauncher.launch(
      source: source,
      displayArguments: _displayArguments(),
    );
    switch (result) {
      case CaptureLaunchStarted():
        break;
      case CaptureLaunchRejected(:final reason):
        // lockBusy 是正常业务状态（已经有一层浮层在等着），不打扰用户。
        debugPrint('本次截图请求未启动：$reason');
      case CaptureLaunchFailed(:final error):
        debugPrint('启动截图失败：$error');
    }
  }

  /// 告诉 `--capture` 进程要抓哪块显示器。
  ///
  /// 用户点菜单的这一刻是唯一能确定“他在哪块屏幕上”的时机，先取一次再传给
  /// 子进程；子进程里的 Rust 和 Swift 都按同一个标识工作。平台不支持时返回空，
  /// 截图进程会用主显示器。
  List<String> _displayArguments() {
    try {
      final display = NativeBridge.instance.cursorDisplay();
      if (display == 0) return const [];
      return ['--display', '$display'];
    } on Object catch (error) {
      debugPrint('读取当前显示器失败：$error');
      return const [];
    }
  }

  /// 调试入口：直接打开 AI 对话窗口（跳过抓屏与浮层）。
  ///
  /// AI 面板在正式流程里属于 `--capture` 进程，所以这里同样起一个子进程，只是多带
  /// 上 `--debug-ai` 让它在启动时就把窗口显示成 AI 面板。
  Future<void> _openAiPanel() async {
    try {
      await Process.start(Platform.resolvedExecutable, [
        '--capture',
        '--debug-ai',
      ], mode: ProcessStartMode.detached);
    } on Object catch (error) {
      debugPrint('打开 AI 对话窗口失败：$error');
    }
  }

  /// 调试入口：直接打开授权引导页调 UI（不影响真实的权限状态）。
  Future<void> _openPermissionGuide() async {
    if (!mounted) return;
    setState(() {
      _showPermissionGuide = true;
      _showShortcutSettings = false;
      _showFirstRunGuide = false;
      _permissionGuideMessage = null;
    });
    // 和捕获进程的窗口尺寸保持一致（见 lib/main.dart）：授权引导要一屏放得下。
    await windowManager.setSize(const Size(560, 480));
    await windowManager.center();
    await showWindow();
    await windowManager.focus();
  }

  /// 引导页里的“我已授权，重新检查”：调试时只反馈当前真实状态。
  Future<void> _checkPermissionForGuide() async {
    final authorized = NativeBridge.instance.screenCaptureAuthorized();
    if (!mounted) return;
    setState(
      () => _permissionGuideMessage = authorized
          ? '调试：当前进程已获得屏幕录制权限。'
          : '调试：当前进程还没有屏幕录制权限。真实截图时会走到这个页面。',
    );
  }

  /// 调试入口里的“重置授权记录”：清掉记录并说明下一步。
  Future<void> _resetPermissionForGuide() async {
    await ScreenCapturePermission.instance.reset();
    if (!mounted) return;
    setState(
      () =>
          _permissionGuideMessage = '调试：已清掉旧的授权记录。下次从菜单栏“立即截屏”或按快捷键时会重新弹出授权请求。',
    );
  }

  Future<void> _closePermissionGuide() async {
    if (mounted) setState(() => _showPermissionGuide = false);
    await windowManager.hide();
  }

  Future<void> _openShortcutSettings({
    SettingsTab tab = SettingsTab.general,
  }) async {
    if (!mounted) return;
    setState(() {
      _settingsTab = tab;
      _showShortcutSettings = true;
      _showFirstRunGuide = false;
      _showPermissionGuide = false;
    });
    // 设置页改用紧凑分段顶栏(56) + 两张合并卡片：「通用」与「AI 功能」都能在
    // 500×460 内完整展示（含 Windows 隐藏标题栏的内缩余量）。
    await windowManager.setSize(const Size(500, 460));
    await windowManager.center();
    await showWindow();
    await windowManager.focus();
  }

  Future<void> _closeShortcutSettings() async {
    if (mounted) setState(() => _showShortcutSettings = false);
    await windowManager.hide();
  }

  Future<void> _quit() async {
    if (_allowClose) return;
    _allowClose = true;
    try {
      await windowManager.setPreventClose(false);
      await trayManager.destroy();
      // GTK can close the hidden window without terminating the
      // GtkApplication event loop. Force-destroy it, then end the tray host.
      await windowManager.destroy();
    } finally {
      // 最后才放锁：放出太早会让下一份实例在快捷键还没注销完的时候启动。
      SingleInstanceGuard.release();
      exitProcessNow();
    }
  }

  /// 托盘图标的点击。
  ///
  /// **macOS**：菜单已经在插件的 `setContextMenu` 里**常驻**挂到 status item 上，点击
  /// （左右键都算）由 AppKit 自己处理，所以正常情况下这个回调根本不会响。插件里已经
  /// 删掉了 `button.performClick` —— 它会在这个按钮自己的 `NSControl.mouseDown:` 跟踪
  /// 循环里再开一层嵌套跟踪，吃掉 mouseUp 后外层永不返回，**主线程永久卡死**，热键和
  /// 通知全部失效（详见 `packages/tray_manager` macOS 插件的 `popUpContextMenu` 注释）。
  /// 万一这里还是被回调了，也只是把已经挂着的菜单再挂一次，不会再进嵌套循环。
  ///
  /// Windows 的本地 tray_manager（`packages/tray_manager/windows/tray_manager_plugin.cpp`）
  /// 在左键 / 右键上都只 invoke Dart 回调，不会自己弹菜单，所以菜单要由这里替它弹。
  ///
  /// Linux 的 AppIndicator 会自己弹菜单，重复调用会弹两次，必须保持 return。
  ///
  /// Windows 还必须传 `bringAppToFront: true`（插件里对应 `SetForegroundWindow(owner)`）：
  /// `TrackPopupMenu` 的契约是**owner 窗口必须是前台窗口**，否则菜单弹出来了却收不到
  /// 键盘/鼠标消息，点菜单外面、按 Esc 都不会关（本机实测：默认值 false 时菜单
  /// 永远不消失）。这个参数只对 Windows 生效，macOS 传它是 no-op，所以只给 Windows 开。
  @override
  void onTrayIconMouseDown() => _popUpTrayMenu();

  @override
  void onTrayIconRightMouseDown() => _popUpTrayMenu();

  void _popUpTrayMenu() {
    if (Platform.isLinux) return;
    unawaited(
      trayManager.popUpContextMenu(
        // 参数被标 deprecated（插件说以后可能移除），但本地副本的 Windows 实现
        // 只在这里读它，去掉它菜单就会卡住不关；等上游换实现时再跟。
        // ignore: deprecated_member_use
        bringAppToFront: Platform.isWindows,
      ),
    );
  }

  @override
  void onWindowClose() {
    if (_allowClose) return;
    if (_showFirstRunGuide) {
      unawaited(_closeFirstRunGuide());
      return;
    }
    if (_showPermissionGuide) {
      unawaited(_closePermissionGuide());
      return;
    }
    unawaited(_closeShortcutSettings());
  }

  @override
  Widget build(BuildContext context) {
    // HaxShot is tray-only. The short-lived --capture process owns the
    // full-screen selection UI; this host only reveals shortcut settings on
    // demand.
    if (_showPermissionGuide) {
      return CapturePermissionGuide(
        message: _permissionGuideMessage,
        onRetry: _checkPermissionForGuide,
        onQuit: _closePermissionGuide,
        onResetPermission: Platform.isMacOS ? _resetPermissionForGuide : null,
      );
    }
    if (_showFirstRunGuide) {
      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () {
            unawaited(_closeFirstRunGuide());
          },
        },
        child: Focus(
          autofocus: true,
          child: FirstRunGuide(
            shortcutLabel: _firstRunShortcutLabel,
            onOpenSettings: () => unawaited(_openSettingsFromFirstRunGuide()),
            onClose: () => unawaited(_closeFirstRunGuide()),
          ),
        ),
      );
    }
    if (_showShortcutSettings) {
      return ShortcutSettingsPage(
        onClose: _closeShortcutSettings,
        initialTab: _settingsTab,
      );
    }
    return const SizedBox.shrink();
  }
}
