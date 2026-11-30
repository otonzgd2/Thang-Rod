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
        child: page,
      ),
    ),
  );
}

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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title ?? 'รายละเอียดสิทธิ')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _load,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ErrorPanel(
                snap.error!,
                onRetry: () => setState(() => _load = _fetch()),
              ),
            ],
          );
        }
        final m = snap.requireData;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              str(m['title']) ?? widget.title ?? '',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (isMock(m['dataStatus'])) const MockBadge(),
                StatusChip(moneyStatusText(m['status'])),
                const StatusChip('ยังไม่ยืนยันสิทธิ', color: Colors.brown),
              ],
            ),
            const SizedBox(height: 12),
            Text('ยอด: ${moneyAmountText(m['amount'])}'),
            if (str(asMap(m['amount'])['note']) case final note?)
              Text(note, style: Theme.of(context).textTheme.bodySmall),
            if (str(m['payer']) case final payer?) Text('ผู้จ่าย: $payer'),
            if (asMaps(m['reasons']).isNotEmpty) ...[
              const SectionTitle('เหตุผล'),
              for (final r in asMaps(m['reasons']))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    r['ok'] == true
                        ? Icons.check_circle_outline
                        : r['ok'] == false
                        ? Icons.cancel_outlined
                        : Icons.help_outline,
                  ),
                  title: Text(str(r['text']) ?? ''),
                ),
            ],
            if (asMaps(m['documents']).isNotEmpty) ...[
              const SectionTitle('เอกสาร'),
              for (final d in asMaps(m['documents']))
                Text('• ${str(d['text']) ?? ''}'),
            ],
            if (asMaps(m['channels']).isNotEmpty) ...[
              const SectionTitle('ช่องทาง'),
              for (final c in asMaps(m['channels']))
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(str(c['title']) ?? ''),
                        if (str(c['detail']) case final d?)
                          Text(d, style: Theme.of(context).textTheme.bodySmall),
                        if (c['url'] != null)
                          SourceButton(url: c['url'], label: 'เปิดช่องทาง'),
                      ],
                    ),
                  ),
                ),
            ],
            if (str(m['after']) case final after?) ...[
              const SectionTitle('หลังยื่น'),
              Text(after),
            ],
            if (str(m['ifNo']) case final ifNo?) ...[
              const SectionTitle('ถ้าไม่ได้รับ'),
              Text(ifNo),
            ],
            if (asMaps(m['sources']).isNotEmpty) ...[
              const SectionTitle('แหล่งข้อมูล'),
              for (final s in asMaps(m['sources']))
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(str(s['title']) ?? ''),
                    if (str(s['checkedAt']) case final at?)
                      Text(
                        'ตรวจเมื่อ $at',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    SourceButton(url: s['url']),
                  ],
                ),
            ],
            if (str(m['sourceNote']) case final note?)
              Text(note, style: Theme.of(context).textTheme.bodySmall),
          ],
        );
      },
    ),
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
      _saveMessage = e.outcomeUnknown
          ? 'ยังไม่ทราบผล ลองบันทึกอีกครั้งได้ ระบบจะไม่บันทึกซ้ำ'
          : e.status == 409
          ? (e.message.isNotEmpty ? e.message : 'ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก')
          : e.message;
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('รายละเอียดงาน')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _load,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ErrorPanel(
                snap.error!,
                onRetry: () => setState(() => _load = _fetch()),
              ),
            ],
          );
        }
        final o = snap.requireData;
        final loc = asMap(o['location']);
        final prov = asMap(o['provenance']);
        final closed =
            ['closed', 'expired'].contains(o['status']) ||
            ['closed', 'expired'].contains(o['availability']);
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              str(o['title']) ?? '',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (str(o['organization']) case final org?) Text(org),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (isMock(prov['dataStatus'])) const MockBadge(),
                if (closed)
                  const StatusChip('ปิดรับแล้ว', color: Colors.red),
                if (o['suspicious'] == true)
                  const StatusChip('น่าสงสัย ตรวจก่อนสมัคร', color: Colors.red),
              ],
            ),
            const SizedBox(height: 12),
            if (str(loc['district']) case final d?) Text('เขต: $d'),
            if (workModeText(loc['workMode']) case final w when w.isNotEmpty)
              Text('รูปแบบ: $w'),
            if (listingMoneyText(o['money']) case final money?)
              Text('ค่าตอบแทนตามประกาศ: $money'),
            if (str(o['description'] ?? o['summary']) case final d?) ...[
              const SizedBox(height: 8),
              Text(d),
            ],
            if (asStrings(o['skills']).isNotEmpty)
              Text('ทักษะ: ${asStrings(o['skills']).join(', ')}'),
            if (asStrings(o['conditions']).isNotEmpty) ...[
              const SectionTitle('เงื่อนไข'),
              for (final c in asStrings(o['conditions'])) Text('• $c'),
            ],
            const SectionTitle('แหล่งข้อมูล'),
            Text(
              [
                ?str(prov['attribution'] ?? prov['provider']),
                if (str(prov['fetchedAt']) case final at?) 'ดึงเมื่อ $at',
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            SourceButton(
              url: prov['sourceUrl'],
              unavailable: prov['linkStatus'] == 'broken',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving || _saved || closed ? null : _save,
              child: Text(
                _saved
                    ? 'บันทึกไว้แล้ว'
                    : closed
                    ? 'ปิดรับแล้ว บันทึกไม่ได้'
                    : 'บันทึกเข้าแผน',
              ),
            ),
            if (_saveMessage != null) ...[
              const SizedBox(height: 8),
              Text(_saveMessage!),
              if (_saved)
                TextButton(
                  onPressed: () => AppScope.of(context).goTo(AppTab.plans),
                  child: const Text('ดูแผนของฉัน ›'),
                ),
            ],
          ],
        );
      },
    ),
  );
}
