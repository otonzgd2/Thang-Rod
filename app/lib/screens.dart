import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'common.dart';
import 'details.dart';

/// Loads one section independently so a missing route does not hide the rest.
class _Section extends StatelessWidget {
  const _Section({
    required this.future,
    required this.builder,
    required this.onRetry,
  });

  final Future<Map<String, dynamic>> future;
  final Widget Function(Map<String, dynamic> data) builder;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: future,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(12),
          child: LinearProgressIndicator(),
        );
      }
      if (snap.hasError) return ErrorPanel(snap.error!, onRetry: onRetry);
      return builder(snap.requireData);
    },
  );
}

String factValueText(Object? value) => switch (value) {
  true => 'ใช่',
  false => 'ไม่ใช่',
  final num n => n.toString(),
  final String s => s,
  _ => '',
};

/// Home reads only confirmed data: profile, facts, money overview and tasks.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<Map<String, dynamic>>? _profile, _facts, _money, _tasks, _taxonomies;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_profile == null) _reload();
  }

  void _reload() {
    final api = AppScope.of(context).api;
    _profile = api.get('/v1/me/profile');
    _facts = api.get('/v1/me/facts');
    _money = api.get('/v1/money');
    _tasks = api.get('/v1/tasks');
    _taxonomies = api.get('/v1/taxonomies').catchError((_) => <String, dynamic>{});
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () async {
      setState(_reload);
      await Future.wait([_facts!, _money!].map((f) => f.catchError((_) => <String, dynamic>{})));
    },
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _Section(
          future: _profile!,
          onRetry: () => setState(_reload),
          builder: (p) => Row(
            children: [
              Expanded(
                child: Text(
                  'สวัสดี ${str(p['displayName']) ?? ''}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              if (isMock(p['dataStatus'])) const MockBadge(),
            ],
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.chat_bubble_outline),
            title: const Text('เล่าเรื่องให้ AI ช่วยดูสิทธิและงาน'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => AppScope.of(context).goTo(AppTab.chat),
          ),
        ),
        const SectionTitle('ข้อมูลที่ยืนยันแล้ว'),
        _Section(
          future: _facts!,
          onRetry: () => setState(_reload),
          builder: (facts) => FutureBuilder<Map<String, dynamic>>(
            future: _taxonomies,
            builder: (context, tax) {
              final defs = asMap(tax.data?['facts']);
              final rows = [
                for (final e in facts.entries)
                  if (e.value != null &&
                      e.key != 'version' &&
                      factValueText(e.value).isNotEmpty)
                    (
                      str(asMap(defs[e.key])['short']) ??
                          str(asMap(defs[e.key])['question']) ??
                          e.key,
                      factValueText(e.value),
                    ),
              ];
              if (rows.isEmpty) {
                return const Text('ยังไม่มีข้อมูลที่คุณยืนยัน');
              }
              return Card(
                child: Column(
                  children: [
                    for (final (label, value) in rows)
                      ListTile(
                        dense: true,
                        title: Text(label),
                        trailing: Text(value),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        const SectionTitle('สิทธิที่ควรตรวจต่อ'),
        _Section(
          future: _money!,
          onRetry: () => setState(_reload),
          builder: (m) {
            final items = asMaps(m['items']);
            if (items.isEmpty) return const Text('ยังไม่มีรายการ');
            return Column(
              children: [
                for (final item in items)
                  Card(
                    child: ListTile(
                      title: Text(str(item['title']) ?? ''),
                      subtitle: Text(
                        '${moneyStatusText(item['status'])} · ยอด: ${moneyAmountText(item['amount'])}',
                      ),
                      trailing: isMock(item['dataStatus'])
                          ? const MockBadge()
                          : const Icon(Icons.chevron_right),
                      onTap: str(item['id']) == null
                          ? null
                          : () => pushScoped(
                              context,
                              MoneyDetailScreen(
                                moneyId: item['id'] as String,
                                title: str(item['title']),
                              ),
                            ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SectionTitle('แผนของฉัน'),
        _Section(
          future: _tasks!,
          onRetry: () => setState(_reload),
          builder: (t) {
            final items = asMaps(t['items']);
            return Card(
              child: ListTile(
                title: Text(
                  items.isEmpty
                      ? 'ยังไม่มีงานในแผน'
                      : 'มี ${items.length} รายการในแผน',
                ),
                subtitle: items.isEmpty
                    ? null
                    : Text(items.map((i) => str(i['title']) ?? '').join(', ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => AppScope.of(context).goTo(AppTab.plans),
              ),
            );
          },
        ),
      ],
    ),
  );
}

const jobSkills = ['ทำอาหาร', 'ทำความสะอาด'];

/// Job search with explicit filters, plus the Bangkok services reference.
class OpportunitiesScreen extends StatefulWidget {
  const OpportunitiesScreen({super.key});

  @override
  State<OpportunitiesScreen> createState() => _OpportunitiesScreenState();
}

class _OpportunitiesScreenState extends State<OpportunitiesScreen> {
  final _district = TextEditingController();
  String? _skill;
  String? _workMode;
  Future<Map<String, dynamic>>? _results;
  bool _profileRead = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_profileRead) {
      _profileRead = true;
      AppScope.of(context).api
          .get('/v1/me/profile')
          .then((p) {
            if (!mounted) return;
            if (str(p['district']) case final d? when _district.text.isEmpty) {
              _district.text = d;
            }
            _search();
          })
          .catchError((_) {
            if (mounted) _search();
          });
    }
  }

  @override
  void dispose() {
    _district.dispose();
    super.dispose();
  }

  void _search() {
    final params = {
      'area': 'bangkok',
      'group': 'job',
      'district': ?str(_district.text),
      'skill': ?_skill,
      'workMode': ?_workMode,
      'limit': '30',
    };
    setState(() {
      _results = AppScope.of(
        context,
      ).api.get(Uri(path: '/v1/opportunities', queryParameters: params).toString());
    });
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Card(
        child: ListTile(
          leading: const Icon(Icons.account_balance_outlined),
          title: const Text('สิทธิและบริการของ กทม.'),
          subtitle: const Text('ข้อมูลอ้างอิง ไม่ใช่การยืนยันสิทธิรายบุคคล'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => pushScoped(context, const BangkokServicesScreen()),
        ),
      ),
      const SectionTitle('หางาน'),
      TextField(
        key: const Key('district-input'),
        controller: _district,
        decoration: const InputDecoration(
          labelText: 'เขต',
          hintText: 'เช่น มีนบุรี',
        ),
        onSubmitted: (_) => _search(),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        children: [
          ChoiceChip(
            label: const Text('ทุกทักษะ'),
            selected: _skill == null,
            onSelected: (_) {
              _skill = null;
              _search();
            },
          ),
          for (final s in jobSkills)
            ChoiceChip(
              label: Text(s),
              selected: _skill == s,
              onSelected: (_) {
                _skill = s;
                _search();
              },
            ),
        ],
      ),
      Wrap(
        spacing: 6,
        children: [
          for (final (mode, label) in [
            (null, 'ทุกรูปแบบ'),
            ('onsite', 'ทำที่สถานที่'),
            ('remote', 'ทำจากบ้าน'),
          ])
            ChoiceChip(
              label: Text(label),
              selected: _workMode == mode,
              onSelected: (_) {
                _workMode = mode;
                _search();
              },
            ),
        ],
      ),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton(onPressed: _search, child: const Text('ค้นหา')),
      ),
      if (_results != null)
        _Section(
          future: _results!,
          onRetry: _search,
          builder: (page) {
            final items = asMaps(page['items']);
            if (items.isEmpty) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ไม่พบงานตามตัวกรองนี้'),
                  if (_district.text.trim().isNotEmpty)
                    TextButton(
                      onPressed: () {
                        _district.clear();
                        _search();
                      },
                      child: const Text('ขยายเป็นทั้งกรุงเทพฯ'),
                    ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('พบ ${page['totalCount'] ?? items.length} รายการ'),
                if (items.any((o) => isMock(asMap(o['provenance'])['dataStatus'])))
                  const Text(
                    'รายการที่มีป้าย DEMO / MOCK เป็นข้อมูลตัวอย่าง ไม่ใช่ประกาศจริง',
                    style: TextStyle(fontSize: 12),
                  ),
                for (final o in items) _OpportunityTile(item: o),
              ],
            );
          },
        ),
    ],
  );
}

class _OpportunityTile extends StatelessWidget {
  const _OpportunityTile({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final loc = asMap(item['location']);
    final money = listingMoneyText(item['money']);
    return Card(
      child: ListTile(
        title: Text(str(item['title']) ?? ''),
        subtitle: Text(
          [
            ?str(loc['district']),
            if (workModeText(loc['workMode']) case final w when w.isNotEmpty) w,
            ?money,
          ].join(' · '),
        ),
        trailing: isMock(asMap(item['provenance'])['dataStatus'])
            ? const MockBadge()
            : const Icon(Icons.chevron_right),
        onTap: str(item['id']) == null
            ? null
            : () => pushScoped(
                context,
                OpportunityDetailScreen(opportunityId: item['id'] as String),
              ),
      ),
    );
  }
}

/// GET /v1/bangkok-services. Shows the API notice and never fills in rows.
class BangkokServicesScreen extends StatefulWidget {
  const BangkokServicesScreen({super.key});

  @override
  State<BangkokServicesScreen> createState() => _BangkokServicesScreenState();
}

class _BangkokServicesScreenState extends State<BangkokServicesScreen> {
  final _query = TextEditingController();
  Future<Map<String, dynamic>>? _load;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load ??= _fetch();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _fetch() {
    final q = str(_query.text);
    return AppScope.of(context).api.get(
      Uri(
        path: '/v1/bangkok-services',
        queryParameters: q == null ? null : {'query': q},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('สิทธิและบริการ กทม.')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TextField(
          controller: _query,
          decoration: const InputDecoration(
            labelText: 'ค้นด้วยคำสั้น',
            hintText: 'เช่น ผู้สูงอายุ น้ำท่วม',
          ),
          onSubmitted: (_) => setState(() => _load = _fetch()),
        ),
        _Section(
          future: _load!,
          onRetry: () => setState(() => _load = _fetch()),
          builder: (r) {
            final items = asMaps(r['items']);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (str(r['notice']) case final n?)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(n, style: const TextStyle(fontSize: 12)),
                  ),
                if (r['available'] != true)
                  const Text('ฐานข้อมูลบริการ กทม. ยังไม่พร้อม')
                else if (items.isEmpty)
                  const Text('ไม่พบรายการตามคำค้น'),
                for (final s in items)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            str(s['title']) ?? '',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const StatusChip('ข้อมูลอ้างอิง ยังไม่ยืนยันสิทธิ'),
                          if (str(s['groups']) case final g?) Text('กลุ่ม: $g'),
                          if (str(s['amountDescription']) case final a?)
                            Text('ยอด/สิ่งที่ได้: $a'),
                          if (str(s['criteria']) case final c?)
                            Text('เงื่อนไข: $c'),
                          if (str(s['contact']) case final c?)
                            Text('ติดต่อ: $c'),
                          if (str(s['researchedAt']) case final at?)
                            Text(
                              'ค้นเมื่อ $at',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          for (final src in asMaps(s['sources']))
                            SourceButton(
                              url: src['url'],
                              label: str(src['title']) ?? 'ดูต้นทาง',
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}

String taskStatusText(Object? status) => switch (status) {
  'active' => 'กำลังทำ',
  'blocked' => 'ติดปัญหา',
  'snoozed' => 'เลื่อนไว้',
  'finished' => 'เสร็จแล้ว',
  _ => '',
};

/// GET /v1/tasks and each task's steps.
class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  Future<Map<String, dynamic>>? _tasks;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tasks ??= AppScope.of(context).api.get('/v1/tasks');
  }

  void _reload() =>
      setState(() => _tasks = AppScope.of(context).api.get('/v1/tasks'));

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () async {
      _reload();
      await _tasks!.catchError((_) => <String, dynamic>{});
    },
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _Section(
          future: _tasks!,
          onRetry: _reload,
          builder: (t) {
            final items = asMaps(t['items']);
            if (items.isEmpty) {
              return const Text(
                'ยังไม่มีงานในแผน บันทึกงานจากแชตหรือหน้าโอกาสได้',
              );
            }
            return Column(
              children: [
                for (final task in items)
                  Card(
                    child: ExpansionTile(
                      title: Text(str(task['title']) ?? ''),
                      subtitle: Text(
                        [
                          taskStatusText(task['status']),
                          'ทำแล้ว ${task['doneCount'] ?? 0}/${asStrings(task['steps']).length} ขั้น',
                        ].where((s) => s.isNotEmpty).join(' · '),
                      ),
                      children: [
                        for (final (i, step) in asStrings(task['steps']).indexed)
                          ListTile(
                            dense: true,
                            leading: Icon(
                              i < ((task['doneCount'] as num?) ?? 0)
                                  ? Icons.check_box_outlined
                                  : Icons.check_box_outline_blank,
                            ),
                            title: Text(step),
                          ),
                        if (str(task['opportunityId']) case final id?)
                          TextButton(
                            onPressed: () => pushScoped(
                              context,
                              OpportunityDetailScreen(opportunityId: id),
                            ),
                            child: const Text('ดูประกาศ ›'),
                          ),
                        if (str(task['moneyId']) case final id?)
                          TextButton(
                            onPressed: () => pushScoped(
                              context,
                              MoneyDetailScreen(moneyId: id),
                            ),
                            child: const Text('ดูรายละเอียดสิทธิ ›'),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}

/// API status, consent and demo reset.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  Future<String>? _health;
  Future<Map<String, dynamic>>? _consents;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _health ??= _checkHealth();
    _consents ??= AppScope.of(context).api.get('/v1/me/consents');
  }

  Future<String> _checkHealth() async {
    final result = await AppScope.of(context).api.get('/v1/health');
    if (result['status'] != 'ok') {
      throw const ApiException(200, 'NOT_READY', 'API ยังไม่พร้อม');
    }
    return switch (result['commit']) {
      final String commit when commit.isNotEmpty =>
        'เชื่อมต่อ API แล้ว · $commit',
      _ => 'เชื่อมต่อ API แล้ว',
    };
  }

  Future<void> _deleteAll() async {
    final scope = AppScope.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ลบข้อมูลทั้งหมดของเครื่องนี้?'),
        content: const Text('ความยินยอม โปรไฟล์ ข้อมูลสถานการณ์ และแผนจะถูกลบ'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await scope.api.send('DELETE', '/v1/me');
      scope.restart(fromConsent: true);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FutureBuilder<String>(
              future: _health,
              builder: (context, snapshot) {
                final checking =
                    snapshot.connectionState != ConnectionState.done;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      checking
                          ? 'กำลังตรวจ API'
                          : snapshot.hasError
                          ? 'เชื่อมต่อ API ไม่ได้'
                          : snapshot.requireData,
                    ),
                    const SizedBox(height: 8),
                    Text(scope.api.baseUrl.origin),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: checking
                          ? null
                          : () => setState(() => _health = _checkHealth()),
                      child: const Text('ตรวจการเชื่อมต่อ'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SectionTitle('ความยินยอม'),
        _Section(
          future: _consents!,
          onRetry: () => setState(
            () => _consents = scope.api.get('/v1/me/consents'),
          ),
          builder: (c) {
            final purposes = asMap(asMap(c['current'])['purposes']);
            if (purposes.isEmpty) return const Text('ยังไม่ได้ให้ความยินยอม');
            return Column(
              children: [
                for (final e in purposes.entries)
                  ListTile(
                    dense: true,
                    title: Text(e.key),
                    trailing: Text(e.value == true ? 'ยินยอม' : 'ไม่ยินยอม'),
                  ),
              ],
            );
          },
        ),
        TextButton(
          onPressed: () => scope.restart(fromConsent: true),
          child: const Text('แก้ไขความยินยอม'),
        ),
        const SectionTitle('เดโม'),
        Text(
          'รหัสเครื่อง: ${scope.api.deviceId}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        TextButton(
          onPressed: () => scope.restart(),
          child: const Text('เลือกผู้ใช้ตัวอย่างใหม่'),
        ),
        TextButton(
          onPressed: _deleteAll,
          child: const Text('ลบข้อมูลทั้งหมดของเครื่องนี้'),
        ),
      ],
    );
  }
}
