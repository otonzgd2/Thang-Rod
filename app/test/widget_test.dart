import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_anywhere/api.dart';
import 'package:money_anywhere/main.dart';

import 'fixtures.dart';
import 'helpers.dart';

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
    'consent, mock persona with skipped ThaID, then five tabs and Home readback',
    (tester) async {
      bigScreen(tester);
      final api = FakeApi({
        ...shellRoutes(),
        'GET /v1/me/consents': consentMissing,
        'GET /v1/privacy/notice': noticeFixture,
        'POST /v1/me/consents': (Object? body) => {
          ...consentGiven['current'] as Map,
        },
        'GET /v1/demo/personas/minburi-mother?sources=thaid': personaPreview,
        'POST /v1/demo/personas/minburi-mother?sources=': personaLoaded,
      });
      await tester.pumpWidget(StarterApp(openApi: () async => api));
      await tester.pumpAndSettle();

      final agree = find.widgetWithText(FilledButton, 'ยินยอมและไปต่อ');
      expect(tester.widget<FilledButton>(agree).onPressed, isNull);
      await tester.tap(find.textContaining('(จำเป็น)'));
      await tester.tap(find.text('อายุ 20 ปีขึ้นไป หรือผู้ปกครองยินยอมแล้ว'));
      await tester.pump();
      await tester.tap(agree);
      await tester.pumpAndSettle();
      final consent = api.callsTo('POST', '/v1/me/consents').single.body as Map;
      expect(consent['purposes'], {'core': true, 'ai': false});
      expect(consent['ageConfirmed'], isTrue);

      // Preview does not write; the persona card is labelled as mock.
      expect(find.text('แม่มีนบุรี (สมมติ)'), findsOneWidget);
      expect(find.text('DEMO / MOCK'), findsOneWidget);
      expect(api.callsTo('POST', '/v1/demo/personas'), isEmpty);
      await tester.tap(find.text('ข้าม ThaID ใช้ผู้ใช้นี้โดยไม่เชื่อม'));
      await tester.pumpAndSettle();
      expect(find.text('ไม่ได้เชื่อม ThaID'), findsOneWidget);
      await tester.tap(find.text('เริ่มใช้งาน'));
      await tester.pumpAndSettle();

      for (final label in ['หน้าแรก', 'คุยกับ AI', 'โอกาส', 'แผนของฉัน', 'บัญชี']) {
        expect(
          find.widgetWithText(NavigationDestination, label),
          findsOneWidget,
        );
      }
      // Home reads confirmed facts; false is shown, unknown (null) is not.
      expect(find.text('อุปกรณ์อาชีพเสียหาย'), findsOneWidget);
      expect(find.text('บ้านได้รับผลกระทบจากน้ำท่วม'), findsOneWidget);
      expect(find.text('ไม่ใช่'), findsOneWidget);
      expect(find.text('work'), findsNothing);
      expect(find.textContaining('รอตรวจยอด'), findsOneWidget);
    },
  );

  testWidgets('mock ThaID link loads the persona with the thaid source', (
    tester,
  ) async {
    bigScreen(tester);
    final api = FakeApi({
      ...shellRoutes(),
      'GET /v1/me/consents': consentMissing,
      'GET /v1/privacy/notice': noticeFixture,
      'POST /v1/me/consents': consentGiven['current'] as Object,
      'GET /v1/demo/personas/minburi-mother?sources=thaid': personaPreview,
      'POST /v1/demo/personas/minburi-mother?sources=thaid': {
        ...personaLoaded,
        'identity': {
          'dataStatus': 'mock',
          'claimsVerified': false,
          'scopes': ['openid'],
          'pidMasked': 'X-XXXX-XXXXX-12-3',
          'claims': {'name': 'นางมาลี สมมติ'},
          'derived': {},
        },
      },
    });
    await tester.pumpWidget(StarterApp(openApi: () async => api));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('(จำเป็น)'));
    await tester.tap(find.text('อายุ 20 ปีขึ้นไป หรือผู้ปกครองยินยอมแล้ว'));
    await tester.pump();
    await tester.tap(find.text('ยินยอมและไปต่อ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('เชื่อม ThaID จำลองและใช้ผู้ใช้นี้'));
    await tester.pumpAndSettle();
    expect(find.textContaining('นางมาลี สมมติ'), findsWidgets);
    expect(find.textContaining('X-XXXX-XXXXX-12-3'), findsOneWidget);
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
