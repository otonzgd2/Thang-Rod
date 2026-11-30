import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'common.dart';

const demoPersonaId = 'minburi-mother';

/// The four services of the reference onboarding (index.html MOCK_SOURCES),
/// in the same order. `field` is the DemoSourceSummary field the API sends
/// for that service; only what the API returns is shown.
class MockSource {
  const MockSource(this.id, this.name, this.summary, this.logo, this.field);

  final String id;
  final String name;
  final String summary;
  final String logo;
  final String field;
}

const mockSources = [
  MockSource(
    'thaid',
    'ThaID',
    'ชื่อ อายุ และเขตตามทะเบียนบ้าน',
    'assets/thang-rot/thaid.png',
    'identity',
  ),
  MockSource(
    'tangRat',
    'ทางรัฐ',
    'สถานะบัตรคนพิการและสวัสดิการ',
    'assets/thang-rot/thangrat.png',
    'disabilityCard',
  ),
  MockSource(
    'socialSecurity',
    'ประกันสังคม (SSO+)',
    'มาตราประกันสังคมและประวัติส่งเงินสมทบ',
    'assets/thang-rot/sso-plus.png',
    'ss33',
  ),
  MockSource(
    'dMyTax',
    'D-MyTax',
    'ปีภาษีและภาษีหัก ณ ที่จ่าย',
    'assets/thang-rot/d-mytax.png',
    'taxWithheld',
  ),
];

const _previewLabels = {
  'name': 'ชื่อ-นามสกุล',
  'age': 'อายุ',
  'district': 'เขตตามทะเบียนบ้าน',
};

/// Result of onboarding, read by the shell to open the first tab.
class StartupResult {
  const StartupResult({required this.connected, required this.found});

  final int connected;
  final int? found;
}

enum _Phase { splash, source, ready, assessing }

/// Reference onboarding (index.html openStartup → openNextMockSource →
/// openFinalStartup → finishMockStartup):
/// splash, one page per service, "พร้อมเริ่มใช้งาน" with the terms, then
/// "กำลังประเมินสิทธิ์และรายได้". Writes happen only after the user accepts:
/// POST /v1/me/consents, then POST /v1/demo/personas/{id}?sources=...
class StartupFlow extends StatefulWidget {
  const StartupFlow({super.key, required this.api, required this.onDone});

  final Api api;
  final void Function(StartupResult result) onDone;

  @override
  State<StartupFlow> createState() => _StartupFlowState();
}

class _StartupFlowState extends State<StartupFlow> {
  _Phase _phase = _Phase.splash;
  final List<bool> _choices = [];
  late final Future<Map<String, dynamic>> _preview = tracked(
    widget.api.get('/v1/demo/personas/$demoPersonaId'),
  );
  late final Future<Map<String, dynamic>> _notice = tracked(
    widget.api.get('/v1/privacy/notice'),
  );
  bool _connecting = false;
  bool _connected = false;
  bool _terms = false;
  bool _ai = false;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _phase = _Phase.source);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  MockSource? get _source =>
      _choices.length < mockSources.length ? mockSources[_choices.length] : null;

  void _choose(bool connect) {
    setState(() {
      _choices.add(connect);
      _connecting = false;
      _connected = false;
      if (_choices.length == mockSources.length) _phase = _Phase.ready;
    });
  }

  void _skipAll() => setState(() {
    while (_choices.length < mockSources.length) {
      _choices.add(false);
    }
    _phase = _Phase.ready;
  });

  void _back() => setState(() {
    if (_choices.isEmpty) return;
    _choices.removeLast();
    _phase = _Phase.source;
  });

  /// Ring fills, then a check, then the next service (reference
  /// connectMockSource). Nothing is written yet.
  void _connect() {
    setState(() => _connecting = true);
    _timer = Timer(const Duration(milliseconds: 950), () {
      if (!mounted) return;
      setState(() => _connected = true);
      _timer = Timer(const Duration(milliseconds: 450), () {
        if (mounted) _choose(true);
      });
    });
  }

  Future<void> _start(Map<String, dynamic> notice) async {
    setState(() {
      _phase = _Phase.assessing;
      _error = null;
    });
    final sources = [
      for (final (i, s) in mockSources.indexed)
        if (_choices[i]) s.id,
    ];
    try {
      await widget.api.send(
        'POST',
        '/v1/me/consents',
        body: {
          'noticeVersion': notice['version'],
          'ageConfirmed': true,
          'purposes': {
            for (final p in asMaps(notice['purposes']))
              p['id'] as String: switch (p['id']) {
                'core' => true,
                'ai' => _ai,
                'gov' => sources.isNotEmpty,
                _ => false,
              },
          },
        },
      );
      await widget.api.send(
        'POST',
        '/v1/demo/personas/$demoPersonaId?sources=${sources.join(',')}',
      );
      int? found;
      try {
        final money = await widget.api.get('/v1/money');
        found = asMaps(money['items'])
            .where((i) => ['likely', 'verified', 'check'].contains(i['status']))
            .length;
      } catch (_) {
        found = null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
      widget.onDone(StartupResult(connected: sources.length, found: found));
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _phase = _Phase.ready;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => switch (_phase) {
    _Phase.splash => const _Splash(),
    _Phase.assessing => const _Splash(status: 'กำลังประเมินสิทธิ์และรายได้'),
    _Phase.source => _sourcePage(_source!),
    _Phase.ready => _readyPage(),
  };

  Widget _steps(int current, {bool all = false}) => Row(
    children: [
      for (var i = 0; i < mockSources.length; i++)
        Expanded(
          child: Container(
            height: 5,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: all || i <= current ? Tr.primary : Tr.line,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
    ],
  );

  Widget _frame({
    required Widget top,
    required String title,
    required String lead,
    required List<Widget> body,
    required List<Widget> foot,
  }) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(8, 8, 8, 0), child: top),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  lead,
                  style: const TextStyle(
                    fontSize: 16,
                    color: Tr.muted,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                ...body,
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, w) in foot.indexed) ...[
                  if (i > 0) const SizedBox(height: 10),
                  w,
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _sourcePage(MockSource source) {
    final step = _choices.length;
    return FutureBuilder<Map<String, dynamic>>(
      future: _preview,
      builder: (context, snap) {
        final rows = _rowsFor(source, snap.data);
        final hasData = rows.isNotEmpty;
        final busy = _connecting;
        return _frame(
          top: Row(
            children: [
              IconButton(
                tooltip: 'ย้อนกลับ',
                onPressed: step == 0 || busy ? null : _back,
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(child: _steps(step)),
              TextButton(
                onPressed: busy ? null : _skipAll,
                child: const Text('ข้าม'),
              ),
            ],
          ),
          title: 'เชื่อมต่อ ${source.name}',
          lead:
              'ทางรอดจะใช้${source.summary} จาก ${source.name} '
              'เพื่อประเมินสิทธิ์และรายได้ของคุณ',
          body: [
            Center(
              child: _Ring(
                logo: source.logo,
                busy: busy,
                done: _connected,
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: Text(
                _connected
                    ? 'เชื่อม ${source.name} แล้ว'
                    : busy
                    ? 'กำลังเชื่อมต่อ ${source.name}…'
                    : '',
                style: const TextStyle(
                  color: Tr.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (snap.connectionState != ConnectionState.done)
              const LinearProgressIndicator()
            else if (snap.hasError)
              ErrorPanel(snap.error!)
            else
              _DataCard(
                rows: rows,
                mock: isMock(snap.data?['dataStatus']),
                empty: 'ผู้ใช้ตัวอย่างนี้ไม่มีข้อมูลจำลองจาก ${source.name}',
              ),
          ],
          foot: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Tr.primary,
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: busy || !hasData ? null : _connect,
              child: Text(hasData ? 'เชื่อมต่อข้อมูลจำลอง' : 'ไม่มีข้อมูลจำลอง'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: Tr.primaryLight,
                foregroundColor: Tr.primary,
                minimumSize: const Size.fromHeight(56),
                shape: const StadiumBorder(),
              ),
              onPressed: busy ? null : () => _choose(false),
              child: const Text('ไว้ภายหลัง'),
            ),
          ],
        );
      },
    );
  }

  /// Rows only from what the API returned for this service.
  List<(String, String)> _rowsFor(MockSource s, Map<String, dynamic>? data) {
    if (data == null) return const [];
    final summary = asMaps(
      data['sources'],
    ).where((x) => x['field'] == s.field).firstOrNull;
    final rows = <(String, String)>[];
    final preview = asMap(summary?['preview']);
    for (final e in preview.entries) {
      if (str(e.value) case final v?) {
        rows.add((_previewLabels[e.key] ?? e.key, v));
      }
    }
    if (s.field == 'identity' && rows.isEmpty) {
      final identity = asMap(data['identity']);
      final claims = asMap(identity['claims']);
      final derived = asMap(identity['derived']);
      if (str(claims['name']) case final v?) rows.add(('ชื่อ-นามสกุล', v));
      if (derived['age'] is num) rows.add(('อายุ', '${derived['age']} ปี'));
      if (str(derived['district']) case final v?) {
        rows.add(('เขตตามทะเบียนบ้าน', v));
      }
    }
    if (rows.isEmpty && summary != null) {
      if (str(summary['value']) case final v?) {
        rows.add((str(summary['label']) ?? s.name, v));
      }
    }
    return rows;
  }

  Widget _readyPage() {
    final n = _choices.where((c) => c).length;
    return FutureBuilder<Map<String, dynamic>>(
      future: _notice,
      builder: (context, snap) {
        final notice = snap.data;
        final aiPurpose = asMaps(
          notice?['purposes'],
        ).where((p) => p['id'] == 'ai').firstOrNull;
        return _frame(
          top: Row(
            children: [
              IconButton(
                tooltip: 'ย้อนกลับ',
                onPressed: _back,
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(child: _steps(mockSources.length, all: true)),
              const SizedBox(width: 48),
            ],
          ),
          title: 'พร้อมเริ่มใช้งาน',
          lead: n > 0
              ? 'เชื่อมแล้ว $n จาก ${mockSources.length} บริการ ทางรอดจะประเมินสิทธิ์และรายได้จากข้อมูลนี้'
              : 'ยังไม่ได้เชื่อมบริการ ใช้งานได้เลย และเชื่อมทีหลังได้ที่หน้าบัญชี',
          body: [
            const Center(child: AppLogo(size: 96)),
            const SizedBox(height: 18),
            TrCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  for (final (i, s) in mockSources.indexed) ...[
                    if (i > 0) const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          _SourceLogo(s.logo, size: 36),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              s.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          _choices.length > i && _choices[i]
                              ? const Pill.ok('เชื่อมแล้ว')
                              : const Text(
                                  'ไว้ภายหลัง',
                                  style: TextStyle(color: Tr.muted),
                                ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (n > 0)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    MockBadge(),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ข้อมูลจากบริการเป็นข้อมูลจำลอง ไม่ได้เชื่อมระบบจริง',
                        style: TextStyle(color: Tr.muted, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            if (aiPurpose != null)
              TrCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: SwitchListTile(
                  value: _ai,
                  onChanged: (v) => setState(() => _ai = v),
                  title: Text(
                    str(aiPurpose['title']) ?? 'ให้ AI ช่วยวิเคราะห์',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(str(aiPurpose['description']) ?? ''),
                ),
              ),
            if (snap.hasError) ErrorPanel(snap.error!),
            if (_error != null) ...[
              ErrorPanel(_error!),
              TextButton(
                onPressed: () =>
                    widget.onDone(const StartupResult(connected: 0, found: null)),
                child: const Text('ข้ามไปก่อน (ไม่มีข้อมูลตัวอย่าง)'),
              ),
            ],
          ],
          foot: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  key: const Key('start-terms'),
                  value: _terms,
                  onChanged: (v) => setState(() => _terms = v == true),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _terms = !_terms),
                    child: Text.rich(
                      TextSpan(
                        text: 'ฉันอายุ 20 ปีขึ้นไป และเมื่อเริ่มใช้งาน ฉันยอมรับ',
                        children: [
                          TextSpan(
                            text: ' เงื่อนไขการใช้บริการและประกาศความเป็นส่วนตัว',
                            style: const TextStyle(
                              decoration: TextDecoration.underline,
                              fontWeight: FontWeight.w700,
                            ),
                            mouseCursor: SystemMouseCursors.click,
                            recognizer: null,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (notice != null)
              TextButton(
                onPressed: () => _showNotice(context, notice),
                child: const Text('อ่านประกาศความเป็นส่วนตัว'),
              ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Tr.primary,
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: _terms && notice != null ? () => _start(notice) : null,
              child: const Text('เริ่มใช้งาน'),
            ),
          ],
        );
      },
    );
  }
}

void _showNotice(BuildContext context, Map<String, dynamic> notice) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            const Text(
              'ประกาศความเป็นส่วนตัว',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            if (str(notice['note']) case final n?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Pill(n, fg: Tr.warn, bg: Tr.warnBg),
              ),
            for (final s in asMaps(notice['sections'])) ...[
              const SizedBox(height: 10),
              Text(
                str(s['title']) ?? '',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(str(s['text']) ?? ''),
            ],
          ],
        ),
      ),
    );

class _SourceLogo extends StatelessWidget {
  const _SourceLogo(this.asset, {this.size = 140});

  final String asset;
  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: Container(
      width: size,
      height: size,
      color: Colors.white,
      child: Image.asset(
        asset,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) =>
            Icon(Icons.badge_outlined, size: size * .5, color: Tr.primary),
      ),
    ),
  );
}

/// Logo inside a ring that fills while "connecting" (reference .cn-ring).
class _Ring extends StatelessWidget {
  const _Ring({required this.logo, required this.busy, required this.done});

  final String logo;
  final bool busy;
  final bool done;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 176,
    height: 176,
    child: Stack(
      alignment: Alignment.center,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: busy || done ? 1 : 0),
          duration: const Duration(milliseconds: 900),
          builder: (context, v, _) => SizedBox(
            width: 176,
            height: 176,
            child: CircularProgressIndicator(
              value: v,
              strokeWidth: 7,
              backgroundColor: Tr.line,
              color: done ? Tr.ok : Tr.primary,
            ),
          ),
        ),
        _SourceLogo(logo, size: 140),
        if (done)
          const Positioned(
            right: 8,
            bottom: 8,
            child: CircleAvatar(
              radius: 20,
              backgroundColor: Tr.ok,
              child: Icon(Icons.check, color: Colors.white),
            ),
          ),
      ],
    ),
  );
}

class _DataCard extends StatelessWidget {
  const _DataCard({
    required this.rows,
    required this.mock,
    required this.empty,
  });

  final List<(String, String)> rows;
  final bool mock;
  final String empty;

  @override
  Widget build(BuildContext context) => TrCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'ข้อมูลจากระบบ',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ),
            if (mock) const MockBadge(),
          ],
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(empty, style: const TextStyle(color: Tr.muted)),
          ),
        for (final (label, value) in rows) ...[
          const Divider(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(label, style: const TextStyle(color: Tr.muted)),
              ),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

/// Logo in the middle of the page (reference task1-01 and the assessing
/// state of finishMockStartup).
class _Splash extends StatelessWidget {
  const _Splash({this.status});

  final String? status;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppLogo(size: 120),
          const SizedBox(height: 16),
          const Text(
            'ทางรอด',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: Tr.primaryDark,
            ),
          ),
          if (status != null) ...[
            const SizedBox(height: 24),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 12),
            Text(status!, style: const TextStyle(color: Tr.muted)),
          ],
        ],
      ),
    ),
  );
}
