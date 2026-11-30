import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_anywhere/api.dart';
import 'package:money_anywhere/main.dart';

import 'fixtures.dart';
import 'helpers.dart';

const _messages = 'POST /v1/ai/conversations/conv-1/messages';

Future<List<Uri>> openChat(
  WidgetTester tester,
  FakeApi api, {
  String text = 'น้ำท่วมร้าน อยากหางานครัวที่มีนบุรี',
}) async {
  bigScreen(tester);
  final opened = <Uri>[];
  await tester.pumpWidget(
    StarterApp(
      openApi: () async => api,
      openUrl: (uri) async {
        opened.add(uri);
        return true;
      },
    ),
  );
  await tester.pumpAndSettle();
  await tapTab(tester, 'คุยกับ AI');
  expect(find.text('สวัสดีค่ะ เล่าเรื่องที่เกิดขึ้นได้เลย'), findsOneWidget);
  await tester.enterText(find.byKey(const Key('chat-input')), text);
  await tester.tap(find.byTooltip('ส่ง'));
  await tester.pumpAndSettle();
  return opened;
}

void main() {
  testWidgets('benefitLinks are provisional with pending amounts and mock label', (
    tester,
  ) async {
    final api = FakeApi({...shellRoutes(), _messages: benefitTurn});
    await openChat(tester, api, text: 'ฉันชื่อมาลี น้ำท่วมร้าน');

    expect(api.callsTo('POST', '/v1/ai/conversations/conv-1/messages').single.body, {
      'text': 'ฉันชื่อมาลี น้ำท่วมร้าน',
    });
    expect(find.text('ตอบโดย AI'), findsOneWidget);
    expect(find.text('ใช้เครื่องมือ: ตรวจสิทธิเบื้องต้น'), findsOneWidget);
    expect(find.text('สิทธิที่ควรตรวจต่อ'), findsOneWidget);
    expect(find.text('DEMO / MOCK'), findsOneWidget);
    expect(find.text('ควรตรวจต่อ · ยอด: รอตรวจยอด'), findsOneWidget);
    expect(find.text('ยังไม่ยืนยันสิทธิ ต้องตรวจเงื่อนไขกับหน่วยงาน'), findsOneWidget);
    expect(
      find.text('ส่งให้ AI แบบปิดบังข้อมูลส่วนตัว: ฉันชื่อ [ชื่อ] น้ำท่วมร้าน'),
      findsOneWidget,
    );
    expect(find.text('ได้รับผลกระทบ'), findsOneWidget);
  });

  testWidgets('update_facts writes only on confirm and links to Home', (
    tester,
  ) async {
    final api = FakeApi({
      ...shellRoutes(),
      _messages: benefitTurn,
      'POST /v1/ai/conversations/conv-1/actions/act-facts-1': {
        'status': 'done',
        'result': {'version': 'v2'},
      },
    });
    await openChat(tester, api);
    expect(find.text('ยังไม่บันทึกจนกว่าคุณกดยืนยัน'), findsOneWidget);
    expect(api.callsTo('POST', '/v1/ai/conversations/conv-1/actions'), isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'ยืนยัน'));
    await tester.pumpAndSettle();
    expect(
      api.callsTo('POST', '/v1/ai/conversations/conv-1/actions').single.body,
      {'decision': 'confirm'},
    );
    expect(find.text('บันทึกข้อมูลแล้ว'), findsOneWidget);
    await tester.tap(find.text('ดูที่หน้าแรก ›'));
    await tester.pumpAndSettle();
    expect(find.text('ข้อมูลที่ยืนยันแล้ว'), findsOneWidget);
    expect(api.callsTo('GET', '/v1/me/facts').length, 2);
  });

  testWidgets('reject sends reject and keeps data unchanged', (tester) async {
    final api = FakeApi({
      ...shellRoutes(),
      _messages: benefitTurn,
      'POST /v1/ai/conversations/conv-1/actions/act-facts-1': {
        'status': 'rejected',
      },
    });
    await openChat(tester, api);
    await tester.tap(find.widgetWithText(OutlinedButton, 'ไม่ใช่'));
    await tester.pumpAndSettle();
    expect(
      api.callsTo('POST', '/v1/ai/conversations/conv-1/actions').single.body,
      {'decision': 'reject'},
    );
    expect(find.text('ไม่ได้บันทึก ข้อมูลเดิมไม่เปลี่ยน'), findsOneWidget);
  });

  testWidgets('job rows: max three, mock label, safe source links, saved state', (
    tester,
  ) async {
    final api = FakeApi({
      ...shellRoutes(),
      _messages: jobTurn([
        jobLink('job-1', actionId: 'act-1'),
        jobLink('job-2', dataStatus: 'curated', sourceUrl: 'javascript:alert(1)'),
        jobLink('job-3', savedTaskId: 'task-3', sourceStatus: 'unavailable'),
        jobLink('job-4', actionId: 'act-4'),
      ]),
    });
    final opened = await openChat(tester, api);

    expect(find.text('ผู้ช่วยครัว job-1'), findsOneWidget);
    expect(find.text('ผู้ช่วยครัว job-3'), findsOneWidget);
    expect(find.text('ผู้ช่วยครัว job-4'), findsNothing);
    expect(find.text('DEMO / MOCK'), findsNWidgets(2));
    expect(find.text('ตรวจแล้ว 2026-11-29'), findsOneWidget);
    expect(find.text('งานครัวเท่านั้น'), findsOneWidget);
    expect(find.text('เขต มีนบุรี'), findsOneWidget);
    expect(find.text('ค่าจ้างตามประกาศ: 400–500 บาท/วัน'), findsNWidgets(3));
    // javascript: and unavailable sources cannot be opened.
    expect(find.text('ต้นทางยังเปิดไม่ได้'), findsNWidgets(2));
    expect(find.text('ดูต้นทาง'), findsOneWidget);
    await tester.tap(find.text('ดูต้นทาง'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://example.org/job')]);
    // The row's save action is not repeated as a separate pending tile.
    expect(find.text('บันทึก ผู้ช่วยครัว job-1'), findsNothing);
    expect(find.text('บันทึกไว้แล้ว · ดูแผน ›'), findsOneWidget);
  });

  testWidgets('lost confirmation retries with the same actionId, then opens plan', (
    tester,
  ) async {
    final api = FakeApi({
      ...shellRoutes(tasks: {'items': [taskFixture]}),
      _messages: jobTurn([jobLink('job-1', actionId: 'act-1')]),
      'POST /v1/ai/conversations/conv-1/actions/act-1': [
        const ApiException(0, 'TIMEOUT', 'API ตอบช้าเกินไป'),
        {
          'status': 'done',
          'result': {'taskId': 'task-1'},
        },
      ],
    });
    await openChat(tester, api);
    await tester.tap(find.text('บันทึกเข้าแผน'));
    await tester.pumpAndSettle();
    expect(
      find.text('ยังไม่ทราบผล ลองยืนยันอีกครั้งได้ ระบบจะไม่บันทึกซ้ำ'),
      findsOneWidget,
    );
    await tester.tap(find.text('บันทึกเข้าแผน'));
    await tester.pumpAndSettle();
    final calls = api.callsTo('POST', '/v1/ai/conversations/conv-1/actions');
    expect(calls.map((c) => c.path).toSet(), {
      '/v1/ai/conversations/conv-1/actions/act-1',
    });
    expect(calls, hasLength(2));
    expect(find.text('บันทึกในแผนของฉันแล้ว'), findsOneWidget);
    await tester.tap(find.text('ดูแผนของฉัน ›'));
    await tester.pumpAndSettle();
    expect(find.text('ผู้ช่วยครัว job-1'), findsWidgets);
    expect(find.textContaining('ทำแล้ว 0/2 ขั้น'), findsOneWidget);
  });

  testWidgets('409 on save shows the closed listing message and stops', (
    tester,
  ) async {
    final api = FakeApi({
      ...shellRoutes(),
      _messages: jobTurn([jobLink('job-1', actionId: 'act-1')]),
      'POST /v1/ai/conversations/conv-1/actions/act-1': const ApiException(
        409,
        'CONFLICT',
        'ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก',
      ),
    });
    await openChat(tester, api);
    await tester.tap(find.text('บันทึกเข้าแผน'));
    await tester.pumpAndSettle();
    expect(find.text('ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก'), findsOneWidget);
    expect(find.text('บันทึกเข้าแผน'), findsNothing);
  });

  testWidgets('old reply without opportunityLinks keeps actions; fallback labelled', (
    tester,
  ) async {
    final api = FakeApi({...shellRoutes(), _messages: legacyTurn});
    await openChat(tester, api);
    expect(find.text('AI ไม่พร้อม ตอบด้วยกฎ'), findsOneWidget);
    expect(find.text('AI ไม่พร้อม ตอบด้วยกฎ: มีงานแม่บ้านหนึ่งรายการ'), findsOneWidget);
    expect(find.text('บันทึกงานแม่บ้านเข้าแผน'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'ยืนยัน'), findsOneWidget);
  });

  testWidgets('fallback reply with rows keeps the label and rows', (tester) async {
    final api = FakeApi({
      ...shellRoutes(),
      _messages: jobTurn([
        jobLink('job-1', actionId: 'act-1'),
      ], aiStatus: 'fallback_rules'),
    });
    await openChat(tester, api);
    expect(find.text('AI ไม่พร้อม ตอบด้วยกฎ'), findsOneWidget);
    expect(find.text('ผู้ช่วยครัว job-1'), findsOneWidget);
  });

  testWidgets('chat route not ready shows the server message and retry', (
    tester,
  ) async {
    bigScreen(tester);
    final api = FakeApi({
      ...shellRoutes(),
      'POST /v1/ai/conversations': const ApiException(
        503,
        'AI_UNAVAILABLE',
        'แชตยังไม่พร้อม',
      ),
    });
    await tester.pumpWidget(StarterApp(openApi: () async => api));
    await tester.pumpAndSettle();
    await tapTab(tester, 'คุยกับ AI');
    expect(find.text('แชตยังไม่พร้อม'), findsOneWidget);
    expect(find.text('ลองใหม่'), findsOneWidget);
  });
}
