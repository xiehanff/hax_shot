import 'dart:io';

import 'package:flutter/material.dart';

import '../../hax_colors.dart';
import '../window/panel_chrome.dart';
import '../window/rounded_window.dart';

/// 首次启动的欢迎页。
///
/// 托盘/菜单栏应用没有 Dock 图标，双击启动后屏幕上不会出现任何东西，新用户会以为
/// 没启动。这一页把四件事说清楚：图标在哪、快捷键是什么、第一次截图会要权限、
/// AI 功能要先填 DeepSeek API Key（主按钮直达设置的「AI 功能」页）。
///
/// 视觉全部来自 `window/panel_chrome.dart`。
class FirstRunGuide extends StatelessWidget {
  const FirstRunGuide({
    required this.shortcutLabel,
    required this.onOpenSettings,
    required this.onClose,
    super.key,
  });

  /// 当前快捷键的展示文案（例如 `⌥+⇧+Z`），为空表示还没设置。
  final String shortcutLabel;

  /// 打开设置的「AI 功能」页：主按钮「配置 API Key」走这里。
  final VoidCallback onOpenSettings;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final trayLocation = Platform.isMacOS ? '菜单栏右侧' : '系统托盘';
    final hasShortcut = shortcutLabel.trim().isNotEmpty;
    // 只有 macOS 需要屏幕录制授权（§36.1）：Windows / Linux 提“权限”只会让人
    // 去找一个不存在的开关。
    final shortcutDetail = Platform.isMacOS
        ? '按下即可框选屏幕区域。首次截图时 macOS 会要求屏幕录制权限。'
        : '按下快捷键即可开始截图。';
    // Windows 11 默认把新程序的托盘图标收进任务栏 `^` 的溢出菜单，而程序没有 API 能把
    // 自己提升出来（只能用户拖出来固定），所以这一行多一句提示。详见 development-guide 18.18。
    final trayDetail = Platform.isWindows
        ? '点击可立即截屏、打开设置或退出。看不到时，点任务栏 ^ 将其拖出固定。'
        : '点击可立即截屏、打开设置或退出，所有操作都从这里开始。';

    return RoundedWindow(
      child: Scaffold(
        backgroundColor: PanelColors.bg,
        body: PanelAmbientBackdrop(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 标题在下面的开场区，顶部条只留拖拽区和关闭按钮。
              PanelHeader(height: 48, onClose: onClose),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 2, 22, 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Center(child: _AppHeroBadge()),
                      const SizedBox(height: 14),
                      const Text(
                        'HaxShot 已在后台运行',
                        textAlign: TextAlign.center,
                        style: PanelText.heroTitle,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '无主窗口常驻于$trayLocation，随时按下快捷键即可截屏。',
                        textAlign: TextAlign.center,
                        style: PanelText.body,
                      ),
                      const SizedBox(height: 20),
                      PanelCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 15,
                        ),
                        child: Column(
                          children: <Widget>[
                            PanelFactRow(
                              icon: Icons.crop_free,
                              title: '截图快捷键',
                              detail: shortcutDetail,
                              trailing: hasShortcut
                                  ? PanelShortcutKeys(
                                      label: shortcutLabel,
                                      compact: true,
                                    )
                                  : const PanelStatusPill(label: '未设置'),
                            ),
                            const PanelDivider(vertical: 13),
                            PanelFactRow(
                              icon: Icons.dock_outlined,
                              title: '$trayLocation图标',
                              detail: trayDetail,
                            ),
                            const PanelDivider(vertical: 13),
                            const PanelFactRow(
                              icon: Icons.auto_awesome_outlined,
                              title: 'AI 功能需要 DeepSeek API Key',
                              detail:
                                  '截图后的提取文字 / 翻译 / 解释 / 深入理解由 DeepSeek 提供，'
                                  '配置并测试通过后即可使用。',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: onClose,
                              style: PanelButtons.secondary,
                              child: const Text('知道了'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              onPressed: onOpenSettings,
                              style: PanelButtons.primary,
                              icon: const Icon(Icons.key_outlined, size: 16),
                              label: const Text('配置 API Key'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 欢迎页居中的应用图标徽标：柔和灰蓝外光 + 细描边圆角底。
class _AppHeroBadge extends StatelessWidget {
  const _AppHeroBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 54,
      height: 54,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: PanelColors.card,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: PanelColors.accentBorder),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: haxAccent.withValues(alpha: 0.16),
            blurRadius: 20,
            spreadRadius: 1,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          'assets/icons/hax_shot.png',
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Icon(
            Icons.screenshot_monitor_outlined,
            size: 26,
            color: PanelColors.accentText,
          ),
        ),
      ),
    );
  }
}
