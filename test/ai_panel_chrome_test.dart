import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hax_shot/features/ai/controllers/hax_ai_controller.dart';
import 'package:hax_shot/features/ai/services/hax_ai_service.dart';
import 'package:hax_shot/features/ai/services/hax_ai_settings_store.dart';
import 'package:hax_shot/features/ai/views/ai_page.dart';
import 'package:hax_shot/features/ai/views/widgets/ai_colors.dart';
import 'package:hax_shot/features/window/rounded_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<HaxAiController> pumpAiPage(
    WidgetTester tester, {
    Map<String, Object> preferences = const {},
  }) async {
    SharedPreferences.setMockInitialValues(preferences);
    final service = HaxAiService(settingsStore: HaxAiSettingsStore());
    final controller = HaxAiController(service: service);
    addTearDown(controller.onClose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: AiPage(controller: controller, onClose: () {}),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('AI 面板用 RoundedWindow 裁圆角（配合透明窗口）', (tester) async {
    await pumpAiPage(tester);
    expect(find.byType(RoundedWindow), findsOneWidget);
  });

  testWidgets('AI 面板顶部条用比正文略亮的底色做区分', (tester) async {
    await pumpAiPage(tester);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == AppColors.titleBarBg,
      ),
      findsOneWidget,
    );
    // 顶部条要和正文底色不同，否则这个区分就没意义了。
    expect(AppColors.titleBarBg, isNot(AppColors.scaffoldBg));
  });

  testWidgets('自定义接口已保存：不需要默认 DeepSeek Key', (tester) async {
    await pumpAiPage(
      tester,
      preferences: {
        'hax_shot.custom_ai_connection.v1': jsonEncode({
          'baseUrl': 'https://example.com/v1',
          'model': 'test-model',
          'apiKey': 'mock-custom-key',
          'supportsImages': true,
        }),
      },
    );
    expect(find.text('输入消息开始对话'), findsOneWidget);
  });

  testWidgets('只输入未保存的 DeepSeek Key：仍然需要配置', (tester) async {
    final controller = await pumpAiPage(tester);
    controller.onApiKeyChanged('unsaved-key');
    await tester.pump();
    expect(controller.hasActiveKey, isFalse);
    expect(find.text('输入消息开始对话'), findsNothing);
  });

  testWidgets('模型设置用独立协议标签，不展示固定服务商卡片', (tester) async {
    final controller = await pumpAiPage(
      tester,
      preferences: {'hax_shot.deepseek_api_key': 'mock-legacy-key'},
    );
    controller.showSettings();
    await tester.pumpAndSettle();

    final label = find.text('接口协议');
    final dropdown = find.byWidgetPredicate(
      (w) => w is DropdownButtonFormField,
    );
    expect(label, findsOneWidget);
    expect(dropdown, findsOneWidget);
    expect(
      tester.getBottomLeft(label).dy,
      lessThan(tester.getTopLeft(dropdown).dy),
    );
    expect(find.text('DeepSeek API Key'), findsNothing);
    expect(find.text('当前 AI 模型'), findsNothing);
    expect(find.text('mock-legacy-key'), findsNothing);
    expect(
      controller.editableConnection?.baseUrl,
      'https://api.deepseek.com/v1',
    );
    expect(await HaxAiSettingsStore().loadCustomConnection(), isNull);
  });
}
