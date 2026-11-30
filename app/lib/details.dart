import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'common.dart';

/// Wraps a pushed route so it keeps the AppScope of the shell.
Future<void> pushScoped(BuildContext context, Widget page) {
  final scope = AppScope.of(context);
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AppScope(
        api: scope.api,
        openUrl: scope.openUrl,
        goTo: (tab) {
          Navigator.of(context).popUntil((route) => route.isFirst);
          scope.goTo(tab);
        },
        restart: scope.restart,
        chatDraft: scope.chatDraft,
        child: page,
      ),
    ),
  );
}

/// Detail page frame: blue header with back button, scrolling body and an
/// optional fixed CTA bar (reference .cta).
class _DetailFrame extends StatelessWidget {
  const _DetailFrame({
    required this.title,
    required this.body,
    this.cta,
  });

  final String title;
  final Widget body;
  final Widget? cta;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        BlueHeader(
          title: title,
          titleSize: 20,
          onBack: () => Navigator.of(context).maybePop(),
        ),
        Expanded(child: body),
        if (cta != null)
          Container(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Tr.line)),
            ),
            child: SafeArea(top: false, child: cta!),
          ),
      ],
    ),
  );
}

Widget _loading() => const Center(child: CircularProgressIndicator());

Widget _failed(Object error, VoidCallback retry) => ListView(
  padding: const EdgeInsets.all(16),
  children: [ErrorPanel(error, onRetry: retry)],
);

/// GET /v1/money/{id}: where the money is, what is known and what to check.
class MoneyDetailScreen extends StatefulWidget {
  const MoneyDetailScreen({super.key, required this.moneyId, this.title});

  final String moneyId;
  final String? title;

  @override
  State<MoneyDetailScreen> createState() => _MoneyDetailScreenState();
}

class _MoneyDetailScreenState extends State<MoneyDetailScreen> {
  Future<Map<String, dynamic>>? _load;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load ??= _fetch();
  }

  Future<Map<String, dynamic>> _fetch() => AppScope.of(
    context,
  ).api.get('/v1/money/${Uri.encodeComponent(widget.moneyId)}');

  IconData _reasonIcon(Object? ok) => ok == true
      ? Icons.check_circle_outline
      : ok == false
      ? Icons.cancel_outlined
      : Icons.help_outline;

  Color _reasonColor(Object? ok) =>
      ok == true ? Tr.ok : ok == false ? Tr.bad : Tr.warn;

  IconData _channelIcon(Object? kind) => switch (kind) {
    'office' => Icons.business_outlined,
    'phone' => Icons.phone_outlined,
    'online' => Icons.computer_outlined,
    _ => Icons.place_outlined,
  };

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _load,
    builder: (context, snap) {
      final m = snap.data;
      return _DetailFrame(
        title: str(m?['title']) ?? widget.title ?? 'รายละเอียดสิทธิ',
        body: snap.connectionState != ConnectionState.done
            ? _loading()
            : snap.hasError
            ? _failed(
                snap.error!,
                () => setState(() => _load = _fetch()),
              )
            : _body(m!),
      );
    },
  );

  Widget _body(Map<String, dynamic> m) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
    children: [
      TrCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconTile(asset: benefitAsset(m), size: 64),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (str(m['payer']) case final payer?)
                        Text(payer, style: const TextStyle(color: Tr.muted)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          moneyStatusPill(m['status']),
                          if (isMock(m['dataStatus'])) const MockBadge(),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              moneyAmountText(m['amount']),
              style: const TextStyle(
                color: Tr.primary,
                fontSize: 26,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (str(asMap(m['amount'])['note']) case final note?)
              Text(note, style: const TextStyle(color: Tr.muted)),
            const SizedBox(height: 10),
            const Pill.warn('ยังไม่ยืนยันสิทธิ ตรวจกับหน่วยงานก่อน'),
          ],
        ),
      ),
      if (asMaps(m['reasons']).isNotEmpty) ...[
        const SectionHeader('เหตุผล'),
        TrCard(
          child: Column(
            children: [
              for (final r in asMaps(m['reasons']))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _reasonIcon(r['ok']),
                        color: _reasonColor(r['ok']),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(str(r['text']) ?? '')),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
      if (asMaps(m['documents']).isNotEmpty) ...[
        const SectionHeader('เอาอะไรไป'),
        TrCard(
          child: Column(
            children: [
              for (final d in asMaps(m['documents']))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.description_outlined,
                        color: Tr.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(str(d['text']) ?? '')),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
      if (asMaps(m['channels']).isNotEmpty) ...[
        const SectionHeader('ไปยื่นที่ไหน'),
        for (final c in asMaps(m['channels']))
          TrCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconTile(icon: _channelIcon(c['kind']), size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        str(c['title']) ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (str(c['detail']) case final d?)
                        Text(d, style: const TextStyle(color: Tr.muted)),
                      if (c['url'] != null)
                        SourceButton(url: c['url'], label: 'เปิดช่องทาง'),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
      if (str(m['after']) != null || str(m['ifNo']) != null) ...[
        const SectionHeader('หลังยื่น'),
        TrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (str(m['after']) case final a?)
                InfoRow(icon: Icons.timer_outlined, label: 'หลังยื่น', value: a),
              if (str(m['ifNo']) case final n?)
                InfoRow(icon: Icons.undo, label: 'ถ้าไม่ผ่าน', value: n),
            ],
          ),
        ),
      ],
      if (asMaps(m['sources']).isNotEmpty) ...[
        const SectionHeader('แหล่งข้อมูล'),
        TrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final s in asMaps(m['sources'])) ...[
                Text(
                  str(s['title']) ?? '',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (str(s['checkedAt']) case final at?)
                  Text(
                    'ตรวจเมื่อ $at',
                    style: const TextStyle(color: Tr.muted, fontSize: 12),
                  ),
                SourceButton(url: s['url']),
              ],
              if (str(m['sourceNote']) case final note?)
                Text(note, style: const TextStyle(color: Tr.muted, fontSize: 12)),
            ],
          ),
        ),
      ],
    ],
  );
}

/// GET /v1/opportunities/{id} and save through POST /v1/tasks.
class OpportunityDetailScreen extends StatefulWidget {
  const OpportunityDetailScreen({super.key, required this.opportunityId});

  final String opportunityId;

  @override
  State<OpportunityDetailScreen> createState() =>
      _OpportunityDetailScreenState();
}

class _OpportunityDetailScreenState extends State<OpportunityDetailScreen> {
  Future<Map<String, dynamic>>? _load;
  bool _saving = false;
  String? _saveMessage;
  bool _saved = false;
  bool _closedByServer = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load ??= _fetch();
  }

  Future<Map<String, dynamic>> _fetch() => AppScope.of(
    context,
  ).api.get('/v1/opportunities/${Uri.encodeComponent(widget.opportunityId)}');

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveMessage = null;
    });
    try {
      await AppScope.of(context).api.send(
        'POST',
        '/v1/tasks',
        body: {'opportunityId': widget.opportunityId},
        headers: {'Idempotency-Key': 'save-${widget.opportunityId}'},
      );
      _saved = true;
      _saveMessage = 'บันทึกในแผนของฉันแล้ว';
    } on ApiException catch (e) {
      if (e.status == 409) _closedByServer = true;
      _saveMessage = e.outcomeUnknown
          ? 'ยังไม่ทราบผล ลองบันทึกอีกครั้งได้ ระบบจะไม่บันทึกซ้ำ'
          : e.status == 409
          ? (e.message.isNotEmpty
                ? e.message
                : 'ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก')
          : e.message;
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _load,
    builder: (context, snap) {
      final o = snap.data;
      final closed =
          _closedByServer ||
          ['closed', 'expired'].contains(o?['status']) ||
          ['closed', 'expired'].contains(o?['availability']);
      return _DetailFrame(
        title: 'รายละเอียดงาน',
        body: snap.connectionState != ConnectionState.done
            ? _loading()
            : snap.hasError
            ? _failed(snap.error!, () => setState(() => _load = _fetch()))
            : _body(o!, closed),
        cta: o == null
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_saveMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Icon(
                            _saved ? Icons.check_circle : Icons.error_outline,
                            color: _saved ? Tr.ok : Tr.warn,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Expanded(child: Text(_saveMessage!)),
                          if (_saved)
                            TextButton(
                              onPressed: () =>
                                  AppScope.of(context).goTo(AppTab.plans),
                              child: const Text('ดูแผนของฉัน ›'),
                            ),
                        ],
                      ),
                    ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: _saving || _saved || closed ? null : _save,
                    child: Text(
                      _saved
                          ? 'บันทึกแล้ว'
                          : closed
                          ? 'ปิดรับแล้ว บันทึกไม่ได้'
                          : _saving
                          ? 'กำลังบันทึก…'
                          : 'บันทึกไว้ในแผนของฉัน',
                    ),
                  ),
                ],
              ),
      );
    },
  );

  Widget _body(Map<String, dynamic> o, bool closed) {
    final loc = asMap(o['location']);
    final prov = asMap(o['provenance']);
    final money = listingMoneyText(o['money']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        TrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconTile(icon: jobIcon(o), size: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          str(o['title']) ?? '',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (str(o['organization']) case final org?)
                          Text(org, style: const TextStyle(color: Tr.muted)),
                      ],
                    ),
                  ),
                ],
              ),
              if (money != null) ...[
                const SizedBox(height: 12),
                Text(
                  '$money (ตามประกาศ)',
                  style: const TextStyle(
                    color: Tr.primary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (isMock(prov['dataStatus'])) const MockBadge(),
                  if (closed)
                    const Pill('ปิดรับแล้ว', fg: Tr.bad, bg: Tr.badBg),
                  if (o['suspicious'] == true)
                    const Pill(
                      'น่าสงสัย ตรวจก่อนสมัคร',
                      fg: Tr.bad,
                      bg: Tr.badBg,
                    ),
                ],
              ),
            ],
          ),
        ),
        const SectionHeader('ข้อมูลงาน'),
        TrCard(
          child: Column(
            children: [
              if (str(loc['district']) case final d?)
                InfoRow(icon: Icons.place_outlined, label: 'เขต', value: d),
              if (workModeText(loc['workMode']) case final w when w.isNotEmpty)
                InfoRow(icon: Icons.work_outline, label: 'รูปแบบ', value: w),
              if (asStrings(o['skills']).isNotEmpty)
                InfoRow(
                  icon: Icons.handyman_outlined,
                  label: 'ทักษะ',
                  value: asStrings(o['skills']).join(', '),
                ),
              if (str(loc['text'] ?? loc['address']) case final t?)
                InfoRow(icon: Icons.map_outlined, label: 'สถานที่', value: t),
            ],
          ),
        ),
        if (str(o['description'] ?? o['summary']) case final d?) ...[
          const SectionHeader('รายละเอียด'),
          TrCard(child: Text(d, style: const TextStyle(height: 1.5))),
        ],
        if (asStrings(o['conditions']).isNotEmpty) ...[
          const SectionHeader('เงื่อนไข'),
          TrCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final c in asStrings(o['conditions']))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.check, size: 18, color: Tr.primary),
                        const SizedBox(width: 8),
                        Expanded(child: Text(c)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SectionHeader('แหล่งข้อมูล'),
        TrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  ?str(prov['attribution'] ?? prov['provider']),
                  if (str(prov['fetchedAt']) case final at?)
                    'ดึงเมื่อ ${at.split('T').first}',
                ].join(' · '),
                style: const TextStyle(color: Tr.muted),
              ),
              SourceButton(
                url: prov['sourceUrl'],
                label: 'ดูประกาศต้นทาง',
                unavailable: prov['linkStatus'] == 'broken',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
