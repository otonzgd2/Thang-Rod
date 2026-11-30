// P3 QA for the โอกาส tab (qa/opportunities-test-cases.md on p3-backend, O01–O08).
//
// setUpAll calls the real backend (contracts/event/backend/test/qa-app-servers.cjs on p3-backend) with the same
// paths the app builds, and records each response. The widgets then run on those recorded responses, so every
// value on screen comes from the backend, not from hand-written fixtures.
//
//   node contracts/event/backend/test/qa-app-servers.cjs      (from a p3-backend checkout)
//   flutter test test/opportunities_qa_test.dart
//
// Optional: --dart-define=QA_API=http://127.0.0.1:8091 --dart-define=QA_API_NO_SERVICES=http://127.0.0.1:8092
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_anywhere/api.dart';
import 'package:money_anywhere/common.dart';
import 'package:money_anywhere/details.dart';
import 'package:money_anywhere/screens.dart';

const qaApi = String.fromEnvironment('QA_API', defaultValue: 'http://127.0.0.1:8091');
const qaNoServices = String.fromEnvironment('QA_API_NO_SERVICES', defaultValue: 'http://127.0.0.1:8092');
const expiredId = 'mock_bangkok_catalogue_d01-job_full-01';
const brokenId = 'mock_bangkok_catalogue_d01-job_full-02';
const minBuri = 'มีนบุรี';
const outsideBangkok = 'บางบัวทอง';
const noMatch = 'zzzzqqqq';

/// The query the app builds in OpportunitiesScreen._search (same keys, same order, empty values left out).
String appQuery({String? q, String? district, String? skill, String? workMode}) => Uri(
  path: '/v1/opportunities',
  queryParameters: {
    'area': 'bangkok',
    'group': 'job',
    'q': ?q,
    'district': ?district,
    'skill': ?skill,
    'workMode': ?workMode,
    'limit': '30',
  },
).toString();

String detailPath(String id) => '/v1/opportunities/${Uri.encodeComponent(id)}';

String servicesPath([String? q]) =>
    Uri(path: '/v1/bangkok-services', queryParameters: q == null ? null : {'query': q}).toString();

/// Answers from responses recorded from the real backend. A request that was not recorded fails with its path.
class RecordedApi extends Api {
  RecordedApi(this.responses, {required super.baseUrl}) : super(deviceId: 'device-qa');

  final Map<String, List<Object>> responses;
  final List<String> calls = [];
  final List<Map<String, String>> headersSent = [];

  @override
  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    Duration? timeout,
  }) async {
    final key = '$method $path';
    calls.add(key);
    headersSent.add(headers);
    final queue = responses[key];
    if (queue == null || queue.isEmpty) {
      throw ApiException(404, 'NOT_RECORDED', 'not recorded: $key');
    }
    final next = queue.length > 1 ? queue.removeAt(0) : queue.first;
    if (next is ApiException) throw next;
    return Map<String, dynamic>.from(next as Map);
  }
}

late Map<String, List<Object>> recorded;
late Map<String, List<Object>> recordedNoServices;
String? skipReason;

Future<Object> fetch(Api api, String method, String path, {Object? body, Map<String, String> headers = const {}}) async {
  try {
    return await api.send(method, path, body: body, headers: headers, timeout: const Duration(seconds: 20));
  } on ApiException catch (e) {
    return e;
  }
}

Future<void> record(Map<String, List<Object>> into, Api api, String method, String path,
    {Object? body, Map<String, String> headers = const {}}) async {
  (into['$method $path'] ??= []).add(await fetch(api, method, path, body: body, headers: headers));
}

Map<String, dynamic> body(Map<String, List<Object>> from, String key) =>
    Map<String, dynamic>.from(from[key]!.first as Map);

List<Map<String, dynamic>> itemsOf(Map<String, List<Object>> from, String path) =>
    asMaps(body(from, 'GET $path')['items']);

String newDevice() {
  final r = Random.secure();
  return 'device-qa-${List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
}

Future<Api> consentedMinBuri(String base) async {
  final api = Api(deviceId: newDevice(), baseUrl: base);
  final notice = await api.get('/v1/privacy/notice');
  await api.send('POST', '/v1/me/consents', body: {
    'noticeVersion': notice['version'],
    'ageConfirmed': true,
    'purposes': {'core': true},
  });
  await api.send('POST', '/v1/demo/personas/minburi-mother');
  return api;
}

Widget host(Api api, Widget child, {UrlOpener? openUrl}) => MaterialApp(
  home: AppScope(
    api: api,
    openUrl: openUrl ?? (_) async => true,
    goTo: (_) {},
    restart: ({bool fromConsent = false}) {},
    chatDraft: ValueNotifier<String?>(null),
    child: Scaffold(body: child),
  ),
);

void big(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 16000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

final tiles = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_OpportunityTile');

/// The count badge on a lane tile (หางาน or สิทธิ์ กทม.).
Finder laneCount(String lane, Object count) => find.descendant(
  of: find.ancestor(of: find.text(lane), matching: find.byType(GestureDetector)).first,
  matching: find.text('$count'),
);

Future<void> searchText(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('opp-search')), text);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

Future<void> pickDistrict(WidgetTester tester, String district) async {
  await tester.tap(find.byKey(const Key('district-chip')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('district-input')), district);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void expectRows(List<Map<String, dynamic>> rows) {
  expect(tiles, findsNWidgets(rows.length));
  for (final o in rows) {
    expect(find.text(o['title'] as String), findsOneWidget);
  }
}

void main() {
  setUpAll(() async {
    // flutter_test replaces HttpClient with a stub; recording needs the real network.
    HttpOverrides.global = null;
    recorded = {};
    recordedNoServices = {};
    try {
      await Api(deviceId: newDevice(), baseUrl: qaApi).get('/v1/health');
    } catch (e) {
      skipReason = 'QA backend not reachable at $qaApi. Start contracts/event/backend/test/qa-app-servers.cjs ($e)';
      return;
    }
    final api = await consentedMinBuri(qaApi);
    await record(recorded, api, 'GET', '/v1/me/profile');
    for (final path in [
      appQuery(district: minBuri),
      appQuery(district: minBuri, skill: 'ทำอาหาร'),
      appQuery(district: minBuri, skill: 'ทำความสะอาด'),
      appQuery(district: minBuri, skill: 'ช่วยงานครัว'),
      appQuery(q: 'ครัว', district: minBuri),
      appQuery(q: noMatch, district: minBuri),
      appQuery(district: outsideBangkok),
      appQuery(),
      servicesPath(),
      servicesPath('ครัว'),
      servicesPath(noMatch),
    ]) {
      await record(recorded, api, 'GET', path);
    }
    final first = itemsOf(recorded, appQuery(district: minBuri, skill: 'ทำความสะอาด')).first['id'] as String;
    for (final id in [first, expiredId, brokenId]) {
      await record(recorded, api, 'GET', detailPath(id));
    }
    // Save the same listing twice (the second open of the detail page), and the expired listing once.
    for (var i = 0; i < 2; i++) {
      await record(recorded, api, 'POST', '/v1/tasks',
          body: {'opportunityId': first}, headers: {'Idempotency-Key': 'save-$first'});
    }
    recorded['POST /v1/tasks expired'] = [
      await fetch(api, 'POST', '/v1/tasks', body: {'opportunityId': expiredId}, headers: {'Idempotency-Key': 'save-$expiredId'}),
    ];
    recorded['GET /v1/tasks'] = [await fetch(api, 'GET', '/v1/tasks')];
    await record(recordedNoServices, Api(deviceId: newDevice(), baseUrl: qaNoServices), 'GET', servicesPath());
    // ignore: avoid_print
    print('QA recorded from $qaApi: ${recorded.keys.length} responses');
  });

  RecordedApi apiFor({Map<String, List<Object>> overrides = const {}}) => RecordedApi(
    {for (final e in {...recorded, ...overrides}.entries) e.key: List.of(e.value)},
    baseUrl: qaApi,
  );

  Future<RecordedApi> openTab(WidgetTester tester, {Map<String, List<Object>> overrides = const {}}) async {
    big(tester);
    final api = apiFor(overrides: overrides);
    await tester.pumpWidget(host(api, const OpportunitiesScreen()));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('O01 district comes from the profile and the หางาน lane count equals totalCount', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    final api = await openTab(tester);
    expect(find.descendant(of: find.byKey(const Key('district-chip')), matching: find.text(minBuri)), findsOneWidget);
    expect(api.calls, contains('GET ${appQuery(district: minBuri)}'));
    final page = body(recorded, 'GET ${appQuery(district: minBuri)}');
    final total = page['totalCount'] as int;
    expect(laneCount('หางาน', total), findsOneWidget, reason: 'lane tile shows totalCount');
    expect(find.text('พบ $total รายการ'), findsOneWidget);
    expectRows(asMaps(page['items']));
  });

  testWidgets('O02 skill chips ทำอาหาร and ทำความสะอาด show only rows for that skill', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    final api = await openTab(tester);
    for (final skill in ['ทำอาหาร', 'ทำความสะอาด']) {
      await tester.tap(find.widgetWithText(ChoiceChip, skill));
      await tester.pumpAndSettle();
      final path = appQuery(district: minBuri, skill: skill);
      expect(api.calls, contains('GET $path'));
      final rows = itemsOf(recorded, path);
      expect(rows.every((o) => asStrings(o['skills']).contains(skill)), isTrue);
      expectRows(rows);
      // ignore: avoid_print
      print('O02 chip $skill shows ${rows.length} rows');
    }
    // Brief: at least 2 kitchen and 2 housekeeping rows in Min Buri. Kitchen is ทำอาหาร + ช่วยงานครัว, as in the
    // backend (service.js KITCHEN_SKILLS). The ทำอาหาร chip alone shows 1 row: reported as an observation.
    final cooking = itemsOf(recorded, appQuery(district: minBuri, skill: 'ทำอาหาร'));
    final helper = itemsOf(recorded, appQuery(district: minBuri, skill: 'ช่วยงานครัว'));
    expect({...cooking.map((o) => o['id']), ...helper.map((o) => o['id'])}.length, greaterThanOrEqualTo(2));
    expect(itemsOf(recorded, appQuery(district: minBuri, skill: 'ทำความสะอาด')).length, greaterThanOrEqualTo(2));
  });

  testWidgets('O03 keyword in opp-search plus district narrows the results and sends q', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    final api = await openTab(tester);
    await searchText(tester, 'ครัว');
    final path = appQuery(q: 'ครัว', district: minBuri);
    expect(api.calls, contains('GET $path'));
    final page = body(recorded, 'GET $path');
    final all = body(recorded, 'GET ${appQuery(district: minBuri)}');
    expect(page['totalCount'] as int, lessThan(all['totalCount'] as int));
    expect(laneCount('หางาน', page['totalCount'] as Object), findsOneWidget);
    expectRows(asMaps(page['items']));
    expect(asMaps(page['items']).every((o) => (o['title'] as String).contains('ครัว')), isTrue);
  });

  testWidgets('O05 every mock row shows DEMO / MOCK and the page shows the disclosure line', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    await openTab(tester);
    final rows = itemsOf(recorded, appQuery(district: minBuri));
    expect(rows.every((o) => asMap(o['provenance'])['dataStatus'] == 'mock'), isTrue);
    expect(tiles, findsNWidgets(rows.length));
    expect(find.descendant(of: tiles, matching: find.byType(MockBadge)), findsNWidgets(rows.length));
    expect(find.text('รายการที่มีป้าย DEMO / MOCK เป็นข้อมูลตัวอย่าง ไม่ใช่ประกาศจริง'), findsOneWidget);
  });

  testWidgets('O06 detail shows the backend row and opens the source on the API origin', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    big(tester);
    final row = itemsOf(recorded, appQuery(district: minBuri, skill: 'ทำความสะอาด')).first;
    final detail = body(recorded, 'GET ${detailPath(row['id'] as String)}');
    final opened = <Uri>[];
    await tester.pumpWidget(host(apiFor(), OpportunityDetailScreen(opportunityId: row['id'] as String),
        openUrl: (uri) async { opened.add(uri); return true; }));
    await tester.pumpAndSettle();
    final money = asMap(detail['money']);
    final prov = asMap(detail['provenance']);
    expect(find.text(detail['title'] as String), findsOneWidget);
    expect(find.text(asMap(detail['location'])['district'] as String), findsOneWidget);
    expect(find.text('${money['min']}–${money['max']} ${money['unit']} (ตามประกาศ)'), findsOneWidget);
    for (final c in asStrings(detail['conditions'])) {
      expect(find.text(c), findsWidgets);
    }
    expect(find.text('${prov['attribution']} · ดึงเมื่อ ${(prov['fetchedAt'] as String).split('T').first}'), findsOneWidget);
    expect(find.byType(MockBadge), findsOneWidget);
    await tester.tap(find.text('ดูประกาศต้นทาง'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), prov['sourceUrl']);
    expect(['http', 'https'], contains(opened.single.scheme));
    expect(opened.single.origin, Uri.parse(qaApi).origin);
  });

  testWidgets('O06b a broken source link shows ต้นทางยังเปิดไม่ได้', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    big(tester);
    expect(asMap(body(recorded, 'GET ${detailPath(brokenId)}')['provenance'])['linkStatus'], 'broken');
    await tester.pumpWidget(host(apiFor(), const OpportunityDetailScreen(opportunityId: brokenId)));
    await tester.pumpAndSettle();
    expect(find.text('ต้นทางยังเปิดไม่ได้'), findsOneWidget);
    expect(find.text('ดูประกาศต้นทาง'), findsNothing);
  });

  testWidgets('O07 saving twice from detail gives the same task, one row in plans', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    big(tester);
    final id = itemsOf(recorded, appQuery(district: minBuri, skill: 'ทำความสะอาด')).first['id'] as String;
    final saves = recorded['POST /v1/tasks']!.cast<Map>();
    expect(saves.length, 2);
    expect(saves[0]['id'], saves[1]['id'], reason: 'the backend returned the same task id');
    expect(asMaps(body(recorded, 'GET /v1/tasks')['items']).length, 1);
    final api = apiFor();
    for (var open = 0; open < 2; open++) {
      await tester.pumpWidget(host(api, OpportunityDetailScreen(key: ValueKey(open), opportunityId: id)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('บันทึกไว้ในแผนของฉัน'));
      await tester.pumpAndSettle();
      expect(find.text('บันทึกแล้ว'), findsOneWidget);
      expect(find.text('บันทึกในแผนของฉันแล้ว'), findsOneWidget);
    }
    final posts = [for (var i = 0; i < api.calls.length; i++) if (api.calls[i] == 'POST /v1/tasks') api.headersSent[i]];
    expect(posts.length, 2);
    expect(posts.every((h) => h['Idempotency-Key'] == 'save-$id'), isTrue, reason: 'the app sends an Idempotency-Key');
  });

  testWidgets('O07b an expired listing reads ปิดรับแล้ว and cannot be saved', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    big(tester);
    expect(body(recorded, 'GET ${detailPath(expiredId)}')['status'], 'expired');
    final refused = recorded['POST /v1/tasks expired']!.single as ApiException;
    expect(refused.status, 409);
    expect(refused.message, contains('ปิดรับแล้ว'));
    await tester.pumpWidget(host(apiFor(), const OpportunityDetailScreen(opportunityId: expiredId)));
    await tester.pumpAndSettle();
    expect(find.text('ปิดรับแล้ว'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'ปิดรับแล้ว บันทึกไม่ได้');
    expect(button, findsOneWidget);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
  });

  testWidgets('O07c a listing that closes after the page opened: 409 message and the button reads ปิดรับแล้ว', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    big(tester);
    final id = itemsOf(recorded, appQuery(district: minBuri, skill: 'ทำความสะอาด')).first['id'] as String;
    // Detail was open when loaded; the save gets the 409 the backend returned for a closed listing.
    final api = apiFor(overrides: {'POST /v1/tasks': [recorded['POST /v1/tasks expired']!.single]});
    await tester.pumpWidget(host(api, OpportunityDetailScreen(opportunityId: id)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('บันทึกไว้ในแผนของฉัน'));
    await tester.pumpAndSettle();
    expect(find.text('ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'ปิดรับแล้ว บันทึกไม่ได้');
    expect(button, findsOneWidget, reason: 'after a 409 the save button should read ปิดรับแล้ว');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
  });

  testWidgets('O08 สิทธิ์ กทม. lane: 25 rows with sources and dates', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    await openTab(tester);
    final all = body(recorded, 'GET ${servicesPath()}');
    expect(all['available'], isTrue);
    final rows = asMaps(all['items']);
    expect(rows.length, 25);
    expect(rows.every((s) => asMaps(s['sources']).isNotEmpty && str(s['researchedAt']) != null), isTrue);
    expect(laneCount('สิทธิ์ กทม.', 25), findsOneWidget);
    await tester.tap(find.text('สิทธิ์ กทม.'));
    await tester.pumpAndSettle();
    expect(find.text(all['notice'] as String), findsOneWidget);
    for (final s in rows) {
      expect(find.text(s['title'] as String), findsOneWidget);
    }
    expect(find.text('ค้นเมื่อ ${rows.first['researchedAt']}'), findsNWidgets(rows.length));
    final sources = rows.fold<int>(0, (n, s) => n + asMaps(s['sources']).length);
    expect(find.byType(SourceButton), findsNWidgets(sources), reason: 'every source of every row is shown');
  });

  testWidgets('O08b a query with no match shows ไม่พบรายการ', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    final api = await openTab(tester);
    await searchText(tester, noMatch);
    expect(api.calls, contains('GET ${servicesPath(noMatch)}'));
    expect(asMaps(body(recorded, 'GET ${servicesPath(noMatch)}')['items']), isEmpty);
    await tester.tap(find.text('สิทธิ์ กทม.'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ไม่พบรายการ'), findsOneWidget);
  });

  testWidgets('O08c a missing services database shows ยังไม่พร้อม and no rows', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    final down = body(recordedNoServices, 'GET ${servicesPath()}');
    expect(down['available'], isFalse);
    expect(asMaps(down['items']), isEmpty);
    await openTab(tester, overrides: {'GET ${servicesPath()}': recordedNoServices['GET ${servicesPath()}']!});
    await tester.tap(find.text('สิทธิ์ กทม.'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ยังไม่พร้อม'), findsWidgets);
    // The notice itself says when the reference was searched; a row line reads ค้นเมื่อ YYYY-MM-DD.
    expect(find.textContaining(RegExp(r'^ค้นเมื่อ \d{4}-\d{2}-\d{2}$')), findsNothing);
    for (final s in asMaps(body(recorded, 'GET ${servicesPath()}')['items'])) {
      expect(find.text(s['title'] as String), findsNothing);
    }
  });

  testWidgets('O04b empty card and widening, with the district coming from the profile instead of the sheet', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    // The recorded profile with its district replaced, so the first search is the recorded no-match request.
    final profile = {...body(recorded, 'GET /v1/me/profile'), 'district': outsideBangkok};
    final api = await openTab(tester, overrides: {'GET /v1/me/profile': [profile]});
    expect(api.calls, contains('GET ${appQuery(district: outsideBangkok)}'));
    expect(body(recorded, 'GET ${appQuery(district: outsideBangkok)}')['totalCount'], 0);
    expect(find.text('ไม่พบงานตามตัวกรองนี้'), findsOneWidget);
    expect(laneCount('หางาน', 0), findsOneWidget);
    await tester.tap(find.text('ขยายเป็นทั้งกรุงเทพฯ'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('GET ${appQuery()}'));
    final total = body(recorded, 'GET ${appQuery()}')['totalCount'] as int;
    expect(total, greaterThan(0));
    expect(find.text('พบ $total รายการ'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('district-chip')), matching: find.text('ทุกเขต')), findsOneWidget);
  });

  // Runs last: in P2's build (587dd7f, still in f2879a7) closing the district sheet uses a disposed TextEditingController
  // (screens.dart _pickDistrict), and that framework error would break every test after it.
  testWidgets('O04 no match shows the empty card, and widening returns rows', (tester) async {
    if (skipReason != null) return markTestSkipped(skipReason!);
    final api = await openTab(tester);
    await pickDistrict(tester, outsideBangkok);
    expect(api.calls, contains('GET ${appQuery(district: outsideBangkok)}'));
    expect(find.text('ไม่พบงานตามตัวกรองนี้'), findsOneWidget);
    expect(find.text('ขยายเป็นทั้งกรุงเทพฯ'), findsOneWidget);
    await tester.tap(find.text('ขยายเป็นทั้งกรุงเทพฯ'));
    await tester.pumpAndSettle();
    expect(api.calls.last == 'GET ${appQuery()}' || api.calls.contains('GET ${appQuery()}'), isTrue);
    final total = body(recorded, 'GET ${appQuery()}')['totalCount'] as int;
    expect(total, greaterThan(0));
    expect(find.text('พบ $total รายการ'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('district-chip')), matching: find.text('ทุกเขต')), findsOneWidget);
  });
}
