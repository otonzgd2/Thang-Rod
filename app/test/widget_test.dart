import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_anywhere/api.dart';
import 'package:money_anywhere/main.dart';

import 'fixtures.dart';
import 'helpers.dart';

Map<String, Object> startupRoutes(Object personaPost, String sources) => {
  ...shellRoutes(),
  'GET /v1/me/consents': consentMissing,
  'GET /v1/privacy/notice': noticeFixture,
  'POST /v1/me/consents': consentGiven['current'] as Object,
  'GET /v1/demo/personas/minburi-mother': personaPreview,
  'POST /v1/demo/personas/minburi-mother?sources=$sources': personaPost,
};

Future<void> acceptAndStart(WidgetTester tester) async {
  expect(find.text('พร้อมเริ่มใช้งาน'), findsOneWidget);
  final start = find.widgetWithText(FilledButton, 'เริ่มใช้งาน');
  expect(tester.widget<FilledButton>(start).onPressed, isNull);
  await tester.tap(find.byKey(const Key('start-terms')));
  await tester.pump();
  await tester.tap(start);
  await tester.pump();
  expect(find.text('กำลังประเมินสิทธิ์และรายได้'), findsOneWidget);
  await tester.pumpAndSettle(const Duration(seconds: 1));
}

void main() {
  testWidgets('API offline shows the URL and retries', (tester) async {
    final api = FakeApi({
      'GET /v1/me/consents': [
        const ApiException(0, 'NETWORK', 'เชื่อมต่อ API ไม่ได้'),
        consentGiven,
      ],
      ...shellRoutes()..remove('GET /v1/me/consents'),
    });
    await tester.pumpWidget(StarterApp(openApi: () async => api));
    await tester.pumpAndSettle();
    expect(find.text('ตรวจการเชื่อมต่อ'), findsOneWidget);
    expect(find.text('http://127.0.0.1:8080'), findsOneWidget);
    await tester.tap(find.text('ตรวจการเชื่อมต่อ'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(5));
  });

  testWidgets(
    'reference onboarding: skip all services, accept terms, land on โอกาส',
    (tester) async {
      bigScreen(tester);
      final api = FakeApi(startupRoutes(personaLoaded, ''));
      await tester.pumpWidget(StarterApp(openApi: () async => api));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pumpAndSettle();

      expect(find.text('เชื่อมต่อ ThaID'), findsOneWidget);
      expect(find.text('DEMO / MOCK'), findsOneWidget);
      // Nothing is written while browsing the services.
      expect(api.callsTo('POST', '/v1/'), isEmpty);
      await tester.tap(find.text('ข้าม'));
      await tester.pumpAndSettle();
      expect(find.text('ไว้ภายหลัง'), findsNWidgets(4));
      await acceptAndStart(tester);

      final consent = api.callsTo('POST', '/v1/me/consents').single.body as Map;
      expect(consent['purposes'], {'core': true, 'ai': false});
      expect(consent['ageConfirmed'], isTrue);
      expect(api.callsTo('POST', '/v1/demo/personas').single.path,
          '/v1/demo/personas/minburi-mother?sources=');
      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('ค้นหา เช่น แม่บ้าน ครัว'), findsOneWidget);
      expect(find.textContaining('ประเมินแล้ว'), findsOneWidget);
    },
  );

  testWidgets('connect mock ThaID, later for the rest, AI consent on', (
    tester,
  ) async {
    bigScreen(tester);
    final api = FakeApi(startupRoutes(personaLoaded, 'thaid'));
    await tester.pumpWidget(StarterApp(openApi: () async => api));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pumpAndSettle();
    expect(find.text('ThaID: นางมาลี สมมติ'), findsNothing);
    expect(find.text('นางมาลี สมมติ'), findsOneWidget);
    await tester.tap(find.text('เชื่อมต่อข้อมูลจำลอง'));
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('เชื่อม ThaID แล้ว'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    for (final name in ['ทางรัฐ', 'ประกันสังคม (SSO+)', 'D-MyTax']) {
      expect(find.text('เชื่อมต่อ $name'), findsOneWidget);
      await tester.tap(find.text('ไว้ภายหลัง'));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('เชื่อมแล้ว 1 จาก 4'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await acceptAndStart(tester);
    final consent = api.callsTo('POST', '/v1/me/consents').single.body as Map;
    expect((consent['purposes'] as Map)['ai'], isTrue);
    expect(api.callsTo('POST', '/v1/demo/personas').single.path,
        '/v1/demo/personas/minburi-mother?sources=thaid');
  });

  testWidgets('Home reads confirmed data only and never invents an amount', (
    tester,
  ) async {
    bigScreen(tester);
    final api = FakeApi(shellRoutes());
    await tester.pumpWidget(StarterApp(openApi: () async => api));
    await tester.pumpAndSettle();
    for (final label in ['หน้าแรก', 'คุยกับ AI', 'โอกาส', 'แผนของฉัน', 'บัญชี']) {
      expect(find.widgetWithText(NavigationDestination, label), findsOneWidget);
    }
    expect(find.text('อุปกรณ์อาชีพเสียหาย'), findsOneWidget);
    expect(find.text('บ้านได้รับผลกระทบจากน้ำท่วม'), findsOneWidget);
    expect(find.text('ไม่ใช่'), findsOneWidget);
    expect(find.text('work'), findsNothing);
    expect(find.text('รอตรวจยอด'), findsOneWidget);
    expect(find.textContaining('฿'), findsNothing);
    expect(find.text('สิ่งแรกที่ควรทำ'), findsOneWidget);
    expect(find.text('ควรตรวจต่อ'), findsOneWidget);
  });

  testWidgets('home Ask AI box fills the chat input without sending', (
    tester,
  ) async {
    bigScreen(tester);
    final api = FakeApi(shellRoutes());
    await tester.pumpWidget(StarterApp(openApi: () async => api));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('home-ask')), 'น้ำท่วมร้าน');
    await tester.tap(find.byTooltip('ถาม AI'));
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(find.byKey(const Key('chat-input')));
    expect(input.controller!.text, 'น้ำท่วมร้าน');
    expect(api.callsTo('POST', '/v1/ai/conversations/conv-1/messages'), isEmpty);
  });

  testWidgets('account tab checks API health', (tester) async {
    bigScreen(tester);
    final api = FakeApi(shellRoutes());
    await tester.pumpWidget(StarterApp(openApi: () async => api));
    await tester.pumpAndSettle();
    await tapTab(tester, 'บัญชี');
    expect(find.text('เชื่อมต่อ API แล้ว · test-commit'), findsOneWidget);
  });
}
