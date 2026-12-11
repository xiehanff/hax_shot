import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../hax_colors.dart';

/// 托盘宿主 / 捕获进程里这些“临时小窗口”（欢迎页、设置页、授权引导）共用的视觉语言。
///
/// 风格目标：克制、精致的现代桌面暗色系。深邃石墨底色 + 1px 细腻描边卡片 + 灰蓝强调，
/// 靠层级留白、柔和顶部环境光与等宽键帽细节区分层次，不用重阴影和杂乱色块。
///
/// **源头是 `lib/hax_colors.dart`**：`accent` / `accentText` / `title` / `success` /
/// `danger` 直接引用那里的常量，半透明的 `accentSoft` / `accentBorder` 等由源头派生。
abstract final class PanelColors {
  /// 窗口底色，比卡片暗一档。
  static const bg = Color(0xFF0F1318);

  /// 卡片 / 内容块底色。
  static const card = Color(0xFF161B22);

  /// 卡片内部凹陷区（快捷键录制槽、分段切换底槽）。
  static const surfaceInset = Color(0xFF10141A);

  /// 卡片描边。
  static const cardBorder = Color(0xFF242C36);

  /// 1px 分割线（比卡片描边更弱）。
  static const hairline = Color(0xFF1E252E);

  /// 键帽底色与描边。
  static const keycapBg = Color(0xFF1D242E);
  static const keycapBorder = Color(0xFF2F3947);

  static const title = haxTextPrimary;
  static const body = Color(0xFFA8B2BF);
  static const muted = Color(0xFF7B8694);

  /// 强调色：灰蓝，直接引用 `hax_colors.dart` 的源头常量。
  static const accent = haxAccent;

  /// 强调色的浅底（图标徽标、提示条）。
  static final accentSoft = haxAccent.withValues(alpha: 0x1F / 255);

  /// 强调色在深底上的文字/图标版本。
  static const accentText = haxAccentBright;

  /// 强调色的浅描边。
  static final accentBorder = haxAccent.withValues(alpha: 0x38 / 255);

  /// 成功 / 已生效态。
  static const success = haxSuccess;
  static final successSoft = haxSuccess.withValues(alpha: 0x1A / 255);
  static final successBorder = haxSuccess.withValues(alpha: 0x38 / 255);

  static const hover = Color(0x14FFFFFF);
  static const danger = haxDanger;
  static const dangerSoft = Color(0x1AFF9A8F);
  static const dangerBorder = Color(0x33FF9A8F);
}

/// 面板里的文字样式，避免每个页面各写一套字号。
abstract final class PanelText {
  static const headerTitle = TextStyle(
    color: PanelColors.title,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: -0.1,
  );

  /// 居中大标题（欢迎页开场版式）。
  static const heroTitle = TextStyle(
    color: PanelColors.title,
    fontSize: 19,
    fontWeight: FontWeight.w700,
    height: 1.25,
    letterSpacing: -0.3,
  );

  static const sectionTitle = TextStyle(
    color: PanelColors.title,
    fontSize: 13.5,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );

  static const body = TextStyle(
    color: PanelColors.body,
    fontSize: 12.5,
    height: 1.55,
  );

  static const factTitle = TextStyle(
    color: PanelColors.title,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );

  static const factDetail = TextStyle(
    color: PanelColors.muted,
    fontSize: 11.5,
    height: 1.5,
  );

  static const note = TextStyle(
    color: PanelColors.muted,
    fontSize: 11.5,
    height: 1.5,
  );
}

/// 按钮样式：一个灰蓝实心主操作，其余是描边 / 纯文字，统一 10px 圆角。
abstract final class PanelButtons {
  static final primary = FilledButton.styleFrom(
    backgroundColor: PanelColors.accent,
    foregroundColor: const Color(0xFF101A24),
    minimumSize: const Size(0, 38),
    padding: const EdgeInsets.symmetric(horizontal: 18),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  );

  static final secondary = OutlinedButton.styleFrom(
    foregroundColor: PanelColors.title,
    backgroundColor: PanelColors.card,
    minimumSize: const Size(0, 38),
    padding: const EdgeInsets.symmetric(horizontal: 16),
    side: const BorderSide(color: PanelColors.cardBorder),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
  );

  static final ghost = TextButton.styleFrom(
    foregroundColor: PanelColors.muted,
    minimumSize: const Size(0, 38),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
  );
}

/// 面板顶部的柔和灰蓝环境光：在纯暗底色上增加一点精致的层次感，不干扰文字对比度。
class PanelAmbientBackdrop extends StatelessWidget {
  const PanelAmbientBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: PanelColors.bg,
        gradient: RadialGradient(
          center: const Alignment(0, -1.15),
          radius: 1.15,
          colors: <Color>[
            haxAccent.withValues(alpha: 0.11),
            PanelColors.bg,
          ],
          stops: const <double>[0.0, 0.72],
        ),
      ),
      child: child,
    );
  }
}

/// 面板顶部条：整条可拖动（窗口没有原生标题栏）。
///
/// 传了 [icon] / [title] 就是“徽标 + 标题”的常规头部（授权引导用）；都不传就只留
/// 拖拽区 + 关闭按钮（欢迎页用居中大标题开场）；也可以传 [center] 放置居中分段切换器。
///
/// 顶部条必须铺满可拖区，但文字会吃掉 hit test，所以左边那块套 `IgnorePointer`，
/// 只留可交互控件和关闭按钮可点。
class PanelHeader extends StatelessWidget {
  const PanelHeader({
    required this.onClose,
    this.icon,
    this.title,
    this.center,
    this.closeTooltip = '关闭',
    this.height = 68,
    super.key,
  });

  final IconData? icon;
  final String? title;
  final Widget? center;
  final VoidCallback onClose;
  final String closeTooltip;
  final double height;

  @override
  Widget build(BuildContext context) {
    final IconData? badgeIcon = icon;
    final String? headerTitle = title;
    final Widget? centerWidget = center;
    // 用 `Positioned.fill` 包住内容行：Stack 的非定位子节点是**顶部对齐**的，
    // 直接塞一个 Row 进去，它只会按自身高度贴在窗口顶边，顶部留白变成 0。
    return SizedBox(
      height: height,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: DragToMoveArea(child: SizedBox.expand()),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: IgnorePointer(
                      child: Row(
                        children: <Widget>[
                          if (badgeIcon != null) ...<Widget>[
                            PanelIconBadge(icon: badgeIcon),
                            const SizedBox(width: 10),
                          ],
                          if (headerTitle != null)
                            Flexible(
                              child: Text(
                                headerTitle,
                                overflow: TextOverflow.ellipsis,
                                style: PanelText.headerTitle,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  PanelCloseButton(tooltip: closeTooltip, onPressed: onClose),
                ],
              ),
            ),
          ),
          if (centerWidget != null)
            Positioned.fill(
              child: Center(child: centerWidget),
            ),
        ],
      ),
    );
  }
}

/// 圆角方形图标底，强调色浅底 + 细描边。
class PanelIconBadge extends StatelessWidget {
  const PanelIconBadge({
    required this.icon,
    this.size = 34,
    this.iconSize = 17,
    super.key,
  });

  final IconData icon;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: PanelColors.accentSoft,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: PanelColors.accentBorder),
      ),
      child: Icon(icon, size: iconSize, color: PanelColors.accentText),
    );
  }
}

class PanelCloseButton extends StatefulWidget {
  const PanelCloseButton({
    required this.onPressed,
    this.tooltip = '关闭',
    super.key,
  });

  final VoidCallback onPressed;
  final String tooltip;

  @override
  State<PanelCloseButton> createState() => _PanelCloseButtonState();
}

class _PanelCloseButtonState extends State<PanelCloseButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: _hovered ? PanelColors.hover : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.close,
              size: 16,
              color: _hovered ? PanelColors.title : PanelColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// 描边圆角卡片。
class PanelCard extends StatelessWidget {
  const PanelCard({
    required this.child,
    this.padding = const EdgeInsets.all(15),
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: PanelColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PanelColors.cardBorder),
      ),
      child: child,
    );
  }
}

/// 卡片里的 1px 分割线。
class PanelDivider extends StatelessWidget {
  const PanelDivider({this.vertical = 12, super.key});

  final double vertical;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: vertical),
      child: const SizedBox(
        height: 1,
        child: ColoredBox(color: PanelColors.hairline),
      ),
    );
  }
}

/// 图标 + 标题 + 说明的一行，用在卡片里；右侧可选放键帽或标签。
class PanelFactRow extends StatelessWidget {
  const PanelFactRow({
    required this.icon,
    required this.title,
    required this.detail,
    this.trailing,
    super.key,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PanelIconBadge(icon: icon, size: 32, iconSize: 15),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: Text(title, style: PanelText.factTitle)),
                  if (trailing != null) ...<Widget>[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(detail, style: PanelText.factDetail),
            ],
          ),
        ),
      ],
    );
  }
}

/// 等宽字体快捷键键帽组合（把 `⌥+⇧+Z` / `Alt+Shift+Z` 拆成独立键帽）。
class PanelShortcutKeys extends StatelessWidget {
  const PanelShortcutKeys({
    required this.label,
    this.compact = false,
    super.key,
  });

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final List<String> parts = label
        .split('+')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: compact ? 4 : 5,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final String key in parts)
          Container(
            constraints: BoxConstraints(minWidth: compact ? 22 : 26),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 6 : 8,
              vertical: compact ? 2.5 : 4,
            ),
            decoration: BoxDecoration(
              color: PanelColors.keycapBg,
              borderRadius: BorderRadius.circular(compact ? 6 : 7),
              border: Border.all(color: PanelColors.keycapBorder),
            ),
            child: Text(
              key,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'GoogleSansMono',
                color: PanelColors.title,
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
      ],
    );
  }
}

enum PanelStatusTone { success, accent, danger, muted }

/// 带状态圆点的紧凑胶囊标签（用于快捷键生效状态等）。
class PanelStatusPill extends StatelessWidget {
  const PanelStatusPill({
    required this.label,
    this.tone = PanelStatusTone.muted,
    super.key,
  });

  final String label;
  final PanelStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color border, Color fg) = switch (tone) {
      PanelStatusTone.success => (
        PanelColors.successSoft,
        PanelColors.successBorder,
        PanelColors.success,
      ),
      PanelStatusTone.accent => (
        PanelColors.accentSoft,
        PanelColors.accentBorder,
        PanelColors.accentText,
      ),
      PanelStatusTone.danger => (
        PanelColors.dangerSoft,
        PanelColors.dangerBorder,
        PanelColors.danger,
      ),
      PanelStatusTone.muted => (
        const Color(0x0DFFFFFF),
        const Color(0x1CFFFFFF),
        PanelColors.muted,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

enum PanelNoteTone { muted, accent, danger }

/// 浅底提示条：终端启动说明、状态提示、错误信息都用它，靠底色区分语气。
class PanelNote extends StatelessWidget {
  const PanelNote({
    required this.text,
    this.icon,
    this.tone = PanelNoteTone.muted,
    super.key,
  });

  final String text;
  final IconData? icon;
  final PanelNoteTone tone;

  @override
  Widget build(BuildContext context) {
    final (Color background, Color border, Color foreground) = switch (tone) {
      PanelNoteTone.accent => (
        PanelColors.accentSoft,
        PanelColors.accentBorder,
        PanelColors.accentText,
      ),
      PanelNoteTone.danger => (
        PanelColors.dangerSoft,
        PanelColors.dangerBorder,
        PanelColors.danger,
      ),
      PanelNoteTone.muted => (
        const Color(0x0DFFFFFF),
        const Color(0x17FFFFFF),
        PanelColors.muted,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 14, color: foreground),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              text,
              style: PanelText.note.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
