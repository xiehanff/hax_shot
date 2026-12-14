import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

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
