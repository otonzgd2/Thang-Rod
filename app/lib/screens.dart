import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'common.dart';
import 'details.dart';
import 'map_screen.dart';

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

String _baht(num v) =>
    '฿${v.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';

/// White pill chip used on gradients (".chip" on the hero / AI box).
class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: .2),
    shape: StadiumBorder(
      side: BorderSide(color: Colors.white.withValues(alpha: .55)),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

/// Home reads only confirmed data: profile, facts, money overview and tasks.
/// Layout follows reference task8-01/task8-03.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<Map<String, dynamic>>? _profile, _facts, _money, _tasks, _taxonomies;
  final _ask = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_profile == null) _reload();
  }

  @override
  void dispose() {
    _ask.dispose();
    super.dispose();
  }

  void _reload() {
    final api = AppScope.of(context).api;
    _profile = tracked(api.get('/v1/me/profile'));
    _facts = tracked(api.get('/v1/me/facts'));
    _money = tracked(api.get('/v1/money'));
    _tasks = tracked(api.get('/v1/tasks'));
    _taxonomies = api
        .get('/v1/taxonomies')
        .catchError((_) => <String, dynamic>{});
  }

  void _askAi([String? text]) {
    final scope = AppScope.of(context);
    final value = (text ?? _ask.text).trim();
    if (value.isNotEmpty) scope.chatDraft.value = value;
    _ask.clear();
    scope.goTo(AppTab.chat);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: RefreshIndicator(
        onRefresh: () async {
          setState(_reload);
          await Future.wait(
            [
              _facts!,
              _money!,
            ].map((f) => f.catchError((_) => <String, dynamic>{})),
          );
        },
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Container(
              padding: EdgeInsets.fromLTRB(20, top + 14, 20, 24),
              decoration: const BoxDecoration(gradient: Tr.heroGradient),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      AppLogo(size: 40),
                      SizedBox(width: 10),
                      Text(
                        'ทางรอด',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _Section(
                    future: _profile!,
                    onRetry: () => setState(_reload),
                    builder: (p) => Row(
                      children: [
                        Expanded(
                          child: Text(
                            'สวัสดี ${str(p['displayName']) ?? ''}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (isMock(p['dataStatus']))
                          const MockBadge(onDark: true),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _Section(
                    future: _money!,
                    onRetry: () => setState(_reload),
                    builder: (m) => _MoneySummary(overview: m),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Section(
                    future: _money!,
                    onRetry: () => setState(_reload),
                    builder: (m) => _FirstThing(overview: m),
                  ),
                  _AskAiBox(controller: _ask, onAsk: _askAi),
                  const SectionHeader('ข้อมูลที่ยืนยันแล้ว'),
                  _Section(
                    future: _facts!,
                    onRetry: () => setState(_reload),
                    builder: (facts) => FutureBuilder<Map<String, dynamic>>(
                      future: _taxonomies,
                      builder: (context, tax) => _FactsCard(
                        facts: facts,
                        defs: asMap(tax.data?['facts']),
                      ),
                    ),
                  ),
                  _Section(
                    future: _tasks!,
                    onRetry: () => setState(_reload),
                    builder: (t) {
                      final items = asMaps(t['items']);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SectionHeader(
                            'แผนของฉัน',
                            trailing: items.isEmpty
                                ? null
                                : '${items.length} แผน',
                          ),
                          TrCard(
                            onTap: () =>
                                AppScope.of(context).goTo(AppTab.plans),
                            child: Row(
                              children: [
                                const IconTile(
                                  icon: Icons.assignment_outlined,
                                  size: 44,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        items.isEmpty
                                            ? 'ยังไม่มีงานในแผน'
                                            : 'มี ${items.length} รายการในแผน',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (items.isNotEmpty)
                                        Text(
                                          items
                                              .map((i) => str(i['title']) ?? '')
                                              .join(', '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Tr.muted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right,
                                  color: Tr.muted,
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
            ),
          ],
        ),
      ),
    );
  }
}

/// Glass card on the hero: total from GET /v1/money. Shows a baht figure only
/// when the API counted one; otherwise "รอตรวจยอด".
class _MoneySummary extends StatelessWidget {
  const _MoneySummary({required this.overview});

  final Map<String, dynamic> overview;

  @override
  Widget build(BuildContext context) {
    final s = asMap(overview['summary']);
    final items = asMaps(overview['items']);
    final monthly = s['monthly'] is num ? s['monthly'] as num : 0;
    final once = s['once'] is num ? s['once'] as num : 0;
    final pending = s['pending'] is num ? s['pending'] as num : 0;
    final known = monthly > 0 || once > 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(Tr.radius),
        border: Border.all(color: Colors.white.withValues(alpha: .3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'เงินที่ควรตรวจต่อ',
                  style: TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .22),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  s['allVerified'] == true ? 'ยืนยันแล้ว' : 'ประมาณการ',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            children: [
              Text(
                known ? _baht(monthly > 0 ? monthly : once) : 'รอตรวจยอด',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 36,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (known)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    monthly > 0 ? 'ต่อเดือน' : 'ครั้งเดียว',
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
            ],
          ),
          Divider(color: Colors.white.withValues(alpha: .3), height: 20),
          Text(
            items.isEmpty
                ? 'ยังไม่มีรายการ เล่าเรื่องให้ AI ช่วยดู'
                : 'จาก ${items.length} รายการ · รอตรวจยอด ${pending.toInt()} รายการ',
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

/// "สิ่งแรกที่ควรทำ": the first money item by the API status order
/// (verified, likely, check, need). Amounts never decide the order.
class _FirstThing extends StatelessWidget {
  const _FirstThing({required this.overview});

  final Map<String, dynamic> overview;

  static const _rank = ['verified', 'likely', 'check', 'need'];

  @override
  Widget build(BuildContext context) {
    final items = asMaps(overview['items']);
    final item = [
      for (final s in _rank) ...items.where((i) => i['status'] == s),
    ].firstOrNull;
    if (item == null) return const SizedBox.shrink();
    final id = str(item['id']);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Tr.radius),
        boxShadow: Tr.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: const Color(0xFFBFE3FB),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: const Text(
              'สิ่งแรกที่ควรทำ',
              style: TextStyle(
                color: Tr.cta,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconTile(asset: benefitAsset(item), size: 64),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            str(item['title']) ?? '',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (str(item['payer']) case final payer?)
                            Text(
                              payer,
                              style: const TextStyle(color: Tr.muted),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'ยอด: ${moneyAmountText(item['amount'])}',
                  style: const TextStyle(
                    color: Tr.primary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    moneyStatusPill(item['status']),
                    if (isMock(item['dataStatus'])) const MockBadge(),
                  ],
                ),
                if (id != null) ...[
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: () => pushScoped(
                      context,
                      MoneyDetailScreen(
                        moneyId: id,
                        title: str(item['title']),
                      ),
                    ),
                    child: const Text('ดูวิธีไปรับเงิน: ที่ไหน เอาอะไรไป'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "ถาม AI" box (reference task8-03). The text goes to the chat input and the
/// user sends it from there.
class _AskAiBox extends StatelessWidget {
  const _AskAiBox({required this.controller, required this.onAsk});

  final TextEditingController controller;
  final void Function([String? text]) onAsk;

  static const _suggestions = ['น้ำท่วมบ้าน มีสิทธิอะไรบ้าง', 'หางานใกล้บ้าน'];

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2B5FDD), Color(0xFF5B9BEE), Color(0xFF8FCDF7)],
      ),
      borderRadius: BorderRadius.circular(22),
      boxShadow: Tr.cardShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.auto_awesome, color: Colors.white),
            SizedBox(width: 8),
            Text(
              'ถาม AI',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const Text(
          'ช่วยหาเงินและงานที่เหมาะกับคุณ',
          style: TextStyle(color: Colors.white),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('home-ask'),
          controller: controller,
          decoration: InputDecoration(
            hintText: 'พิมพ์คำถาม',
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(999),
              borderSide: BorderSide.none,
            ),
            suffixIcon: Padding(
              padding: const EdgeInsets.all(4),
              child: IconButton.filled(
                tooltip: 'ถาม AI',
                style: IconButton.styleFrom(backgroundColor: Tr.primary),
                icon: const Icon(Icons.arrow_forward, color: Colors.white),
                onPressed: () => onAsk(),
              ),
            ),
          ),
          onSubmitted: (_) => onAsk(),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in _suggestions)
              _GlassChip(label: s, onTap: () => onAsk(s)),
          ],
        ),
      ],
    ),
  );
}

class _FactsCard extends StatelessWidget {
  const _FactsCard({required this.facts, required this.defs});

  final Map<String, dynamic> facts;
  final Map<String, dynamic> defs;

  @override
  Widget build(BuildContext context) {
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
      return const TrCard(
        child: Row(
          children: [
            Icon(Icons.lock_outline, color: Tr.muted),
            SizedBox(width: 10),
            Expanded(child: Text('ยังไม่มีข้อมูลที่คุณยืนยัน')),
          ],
        ),
      );
    }
    return TrCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        children: [
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: Tr.ok, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(label)),
                  Text(
                    value,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

const jobSkills = ['ทำอาหาร', 'ทำความสะอาด'];

enum _Lane { jobs, services }

/// Opportunities (reference task4-05): blue header with search and district,
/// lane tiles, then result cards. Jobs come from GET /v1/opportunities and
/// rights from GET /v1/bangkok-services.
class OpportunitiesScreen extends StatefulWidget {
  const OpportunitiesScreen({super.key});

  @override
  State<OpportunitiesScreen> createState() => _OpportunitiesScreenState();
}

class _OpportunitiesScreenState extends State<OpportunitiesScreen> {
  final _district = TextEditingController();
  final _query = TextEditingController();
  _Lane _lane = _Lane.jobs;
  String? _skill;
  String? _workMode;
  Future<Map<String, dynamic>>? _results;
  Future<Map<String, dynamic>>? _services;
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
    _query.dispose();
    super.dispose();
  }

  void _search() {
    final api = AppScope.of(context).api;
    final params = {
      'area': 'bangkok',
      'group': 'job',
      'q': ?str(_query.text),
      'district': ?str(_district.text),
      'skill': ?_skill,
      'workMode': ?_workMode,
      'limit': '30',
    };
    final q = str(_query.text);
    setState(() {
      _results = tracked(
        api.get(
          Uri(path: '/v1/opportunities', queryParameters: params).toString(),
        ),
      );
      _services = tracked(
        api.get(
          Uri(
            path: '/v1/bangkok-services',
            queryParameters: q == null ? null : {'query': q},
          ).toString(),
        ),
      );
    });
  }

  // In-app Bangkok map; picking a district filters the job list.
  Future<void> _openMap() async {
    final scope = AppScope.of(context);
    final picked = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => AppScope(
          api: scope.api,
          openUrl: scope.openUrl,
          goTo: scope.goTo,
          restart: scope.restart,
          chatDraft: scope.chatDraft,
          child: OpportunityMapScreen(selected: str(_district.text)),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _district.text = picked;
    setState(() => _lane = _Lane.jobs);
    _search();
  }

  Future<void> _pickDistrict() async {
    final edit = TextEditingController(text: _district.text);
    final value = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'เลือกเขต',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('district-input'),
              controller: edit,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'เช่น มีนบุรี'),
              onSubmitted: (v) => Navigator.pop(context, v),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, edit.text),
              child: const Text('ใช้เขตนี้'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('ทุกเขต (ทั้งกรุงเทพฯ)'),
            ),
          ],
        ),
      ),
    );
    edit.dispose();
    if (value == null) return;
    _district.text = value.trim();
    _search();
  }

  @override
  Widget build(BuildContext context) {
    final district = str(_district.text);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        BlueHeader(
          title: 'โอกาส',
          bottom: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('opp-search'),
                      controller: _query,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        hintText: 'ค้นหา เช่น แม่บ้าน ครัว',
                        prefixIcon: Icon(Icons.search),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(999)),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (_) => _search(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    key: const Key('district-chip'),
                    color: Colors.white,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: _pickDistrict,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.place_outlined,
                              color: Tr.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              district ?? 'ทุกเขต',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Icon(Icons.expand_more, color: Tr.muted),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _LaneTile(
                    icon: Icons.work_outline,
                    label: 'หางาน',
                    selected: _lane == _Lane.jobs,
                    count: _results,
                    countOf: (r) =>
                        r['totalCount'] ?? asMaps(r['items']).length,
                    onTap: () => setState(() => _lane = _Lane.jobs),
                  ),
                  const SizedBox(width: 14),
                  _LaneTile(
                    icon: Icons.volunteer_activism_outlined,
                    label: 'สิทธิ์ กทม.',
                    selected: _lane == _Lane.services,
                    count: _services,
                    countOf: (r) => asMaps(r['items']).length,
                    onTap: () => setState(() => _lane = _Lane.services),
                  ),
                  const SizedBox(width: 14),
                  _LaneTile(
                    key: const Key('opp-map'),
                    icon: Icons.map_outlined,
                    label: 'แผนที่',
                    selected: false,
                    count: null,
                    countOf: (_) => null,
                    onTap: _openMap,
                  ),
                ],
              ),
              if (_lane == _Lane.jobs) ...[
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (value, label) in [
                        (null, 'ทุกทักษะ'),
                        for (final s in jobSkills) (s, s),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            backgroundColor: Colors.white,
                            label: Text(label),
                            selected: _skill == value,
                            onSelected: (_) {
                              _skill = value;
                              _search();
                            },
                          ),
                        ),
                      ChoiceChip(
                        backgroundColor: Colors.white,
                        label: const Text('ทำจากบ้าน'),
                        selected: _workMode == 'remote',
                        onSelected: (_) {
                          _workMode = _workMode == 'remote' ? null : 'remote';
                          _search();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          child: _lane == _Lane.jobs ? _jobs() : _servicesList(),
        ),
      ],
    );
  }

  Widget _jobs() {
    if (_results == null) return const LinearProgressIndicator();
    return _Section(
      future: _results!,
      onRetry: _search,
      builder: (page) {
        final items = asMaps(page['items']);
        if (items.isEmpty) {
          return TrCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ไม่พบงานตามตัวกรองนี้',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                if (_district.text.trim().isNotEmpty)
                  TextButton(
                    onPressed: () {
                      _district.clear();
                      _search();
                    },
                    child: const Text('ขยายเป็นทั้งกรุงเทพฯ'),
                  ),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'พบ ${page['totalCount'] ?? items.length} รายการ',
              style: const TextStyle(color: Tr.muted),
            ),
            if (items.any((o) => isMock(asMap(o['provenance'])['dataStatus'])))
              const Padding(
                padding: EdgeInsets.only(top: 2, bottom: 8),
                child: Text(
                  'รายการที่มีป้าย DEMO / MOCK เป็นข้อมูลตัวอย่าง ไม่ใช่ประกาศจริง',
                  style: TextStyle(fontSize: 12, color: Tr.muted),
                ),
              ),
            for (final o in items) _OpportunityTile(item: o),
          ],
        );
      },
    );
  }

  Widget _servicesList() {
    if (_services == null) return const LinearProgressIndicator();
    return _Section(
      future: _services!,
      onRetry: _search,
      builder: (r) => BangkokServicesList(result: r),
    );
  }
}

class _LaneTile extends StatelessWidget {
  const _LaneTile({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.count,
    required this.countOf,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Future<Map<String, dynamic>>? count;
  final Object? Function(Map<String, dynamic>) countOf;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 76,
                height: 64,
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: .18),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: selected
                        ? Tr.sky
                        : Colors.white.withValues(alpha: .35),
                    width: selected ? 3 : 1,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 30,
                  color: selected ? Tr.primary : Colors.white,
                ),
              ),
              Positioned(
                right: -6,
                top: -8,
                child: FutureBuilder<Map<String, dynamic>>(
                  future: count,
                  builder: (context, snap) {
                    final n = snap.hasData ? countOf(snap.data!) : null;
                    if (n == null) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Tr.primary, width: 1.5),
                      ),
                      child: Text(
                        '$n',
                        style: const TextStyle(
                          color: Tr.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );
}

class _OpportunityTile extends StatelessWidget {
  const _OpportunityTile({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final loc = asMap(item['location']);
    final money = listingMoneyText(item['money']);
    final mock = isMock(asMap(item['provenance'])['dataStatus']);
    final meta = [
      if (str(loc['district']) case final d?) 'เขต${d.replaceFirst('เขต', '')}',
      if (workModeText(loc['workMode']) case final w when w.isNotEmpty) w,
    ].join(' · ');
    return TrCard(
      onTap: str(item['id']) == null
          ? null
          : () => pushScoped(
              context,
              OpportunityDetailScreen(opportunityId: item['id'] as String),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: jobIcon(item), size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  str(item['title']) ?? '',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (str(item['organization']) case final org?)
                  Text(org, style: const TextStyle(color: Tr.muted)),
                if (money != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '$money (ตามประกาศ)',
                      style: const TextStyle(
                        color: Tr.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        style: const TextStyle(color: Tr.muted, fontSize: 13),
                      ),
                    if (mock) const MockBadge(),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Rows from GET /v1/bangkok-services. Shows the API notice and never fills
/// in rows, amounts or links.
class BangkokServicesList extends StatelessWidget {
  const BangkokServicesList({super.key, required this.result});

  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final items = asMaps(result['items']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (str(result['notice']) case final n?)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Tr.warnBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              n,
              style: const TextStyle(fontSize: 13, color: Tr.warn),
            ),
          ),
        if (result['available'] != true)
          const TrCard(child: Text('ฐานข้อมูลบริการ กทม. ยังไม่พร้อม'))
        else if (items.isEmpty)
          const TrCard(child: Text('ไม่พบรายการตามคำค้น')),
        for (final s in items)
          TrCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconTile(asset: benefitAsset(s), size: 52),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            str(s['title']) ?? '',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Pill.warn('ข้อมูลอ้างอิง ยังไม่ยืนยันสิทธิ'),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (str(s['groups']) case final g?) Text('กลุ่ม: $g'),
                if (str(s['amountDescription']) case final a?)
                  Text(
                    'ยอด/สิ่งที่ได้: $a',
                    style: const TextStyle(
                      color: Tr.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (str(s['criteria']) case final c?) Text('เงื่อนไข: $c'),
                if (str(s['contact']) case final c?) Text('ติดต่อ: $c'),
                if (str(s['researchedAt']) case final at?)
                  Text(
                    'ค้นเมื่อ $at',
                    style: const TextStyle(color: Tr.muted, fontSize: 12),
                  ),
                for (final src in asMaps(s['sources']))
                  SourceButton(
                    url: src['url'],
                    label: str(src['title']) ?? 'ดูต้นทาง',
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

String taskStatusText(Object? status) => switch (status) {
  'active' => 'กำลังทำ',
  'blocked' => 'ติดปัญหา',
  'snoozed' => 'เลื่อนไว้',
  'finished' => 'เสร็จแล้ว',
  _ => '',
};

/// GET /v1/tasks (reference task7-01).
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
    _tasks ??= tracked(AppScope.of(context).api.get('/v1/tasks'));
  }

  void _reload() => setState(
    () => _tasks = tracked(AppScope.of(context).api.get('/v1/tasks')),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _tasks,
    builder: (context, snap) {
      final items = asMaps(snap.data?['items']);
      return RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _tasks!.catchError((_) => <String, dynamic>{});
        },
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            BlueHeader(
              title: 'แผนของฉัน',
              subtitle: snap.hasData ? '${items.length} แผนที่บันทึก' : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: snap.connectionState != ConnectionState.done
                  ? const LinearProgressIndicator()
                  : snap.hasError
                  ? ErrorPanel(snap.error!, onRetry: _reload)
                  : items.isEmpty
                  ? const TrCard(
                      child: Row(
                        children: [
                          IconTile(icon: Icons.assignment_outlined, size: 44),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'ยังไม่มีงานในแผน บันทึกงานจากแชตหรือหน้าโอกาสได้',
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      children: [for (final t in items) _PlanCard(task: t)],
                    ),
            ),
          ],
        ),
      );
    },
  );
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.task});

  final Map<String, dynamic> task;

  void _open(BuildContext context) {
    final steps = asStrings(task['steps']);
    final done = (task['doneCount'] as num?)?.toInt() ?? 0;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text(
              str(task['title']) ?? '',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'ทำแล้ว $done/${steps.length} ขั้น',
              style: const TextStyle(color: Tr.muted),
            ),
            const SizedBox(height: 8),
            for (final (i, step) in steps.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  i < done ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: i < done ? Tr.ok : Tr.edge,
                ),
                title: Text(step),
              ),
            if (str(task['opportunityId']) case final id?)
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  pushScoped(context, OpportunityDetailScreen(opportunityId: id));
                },
                child: const Text('ดูประกาศ ›'),
              ),
            if (str(task['moneyId']) case final id?)
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  pushScoped(context, MoneyDetailScreen(moneyId: id));
                },
                child: const Text('ดูรายละเอียดสิทธิ ›'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final steps = asStrings(task['steps']);
    final done = (task['doneCount'] as num?)?.toInt() ?? 0;
    final next = done < steps.length ? steps[done] : null;
    final isJob = str(task['opportunityId']) != null;
    final category =
        str(task['category']) ?? (isJob ? 'งาน' : 'สิทธิ์และสวัสดิการ');
    return TrCard(
      onTap: () => _open(context),
      child: Row(
        children: [
          isJob
              ? IconTile(icon: jobIcon(task), size: 60)
              : IconTile(asset: benefitAsset(task), size: 60),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        category,
                        style: const TextStyle(
                          color: Tr.primaryDark,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (taskStatusText(task['status']) case final s
                        when s.isNotEmpty)
                      StatusChip(s),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  str(task['title']) ?? '',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (next != null)
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(
                          text: 'ขั้นถัดไป ',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: next),
                      ],
                    ),
                    style: const TextStyle(color: Tr.muted),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 6,
                          value: steps.isEmpty ? 0 : done / steps.length,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'ทำแล้ว $done/${steps.length} ขั้น',
                      style: const TextStyle(color: Tr.muted, fontSize: 13),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Tr.muted),
        ],
      ),
    );
  }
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
  Future<Map<String, dynamic>>? _notice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final api = AppScope.of(context).api;
    _health ??= tracked(_checkHealth());
    _consents ??= tracked(api.get('/v1/me/consents'));
    _notice ??= api
        .get('/v1/privacy/notice')
        .catchError((_) => <String, dynamic>{});
    // Restore the saved large-text choice once for this device.
    _settings ??= api.get('/v1/me/settings').then((s) {
      if (s['largeText'] is bool) largeText.value = s['largeText'] as bool;
      return s;
    }).catchError((_) => <String, dynamic>{});
  }

  Future<Map<String, dynamic>>? _settings;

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
      padding: EdgeInsets.zero,
      children: [
        const BlueHeader(title: 'บัญชี'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TrCard(
                child: FutureBuilder<String>(
                  future: _health,
                  builder: (context, snapshot) {
                    final checking =
                        snapshot.connectionState != ConnectionState.done;
                    return Row(
                      children: [
                        IconTile(
                          icon: snapshot.hasError
                              ? Icons.wifi_off
                              : Icons.cloud_done_outlined,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                checking
                                    ? 'กำลังตรวจ API'
                                    : snapshot.hasError
                                    ? 'เชื่อมต่อ API ไม่ได้'
                                    : snapshot.requireData,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                scope.api.baseUrl.origin,
                                style: const TextStyle(color: Tr.muted),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: checking
                              ? null
                              : () => setState(
                                  () => _health = tracked(_checkHealth()),
                                ),
                          child: const Text('ตรวจการเชื่อมต่อ'),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SectionHeader('การแสดงผล'),
              TrCard(
                child: ValueListenableBuilder<bool>(
                  valueListenable: largeText,
                  builder: (context, large, _) => SwitchListTile(
                    key: const Key('large-text'),
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.text_increase),
                    title: const Text(
                      'ตัวอักษรใหญ่',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text('ขยายตัวอักษรทุกหน้า'),
                    value: large,
                    onChanged: (v) {
                      largeText.value = v;
                      // Saved per device; the screen already changed, so a failed save is not shown.
                      scope.api
                          .send('PATCH', '/v1/me/settings', body: {'largeText': v})
                          .catchError((_) => <String, dynamic>{});
                    },
                  ),
                ),
              ),
              const SectionHeader('ความยินยอม'),
              _Section(
                future: _consents!,
                onRetry: () => setState(
                  () => _consents = tracked(scope.api.get('/v1/me/consents')),
                ),
                builder: (c) {
                  final purposes = asMap(asMap(c['current'])['purposes']);
                  if (purposes.isEmpty) {
                    return const TrCard(child: Text('ยังไม่ได้ให้ความยินยอม'));
                  }
                  return FutureBuilder<Map<String, dynamic>>(
                    future: _notice,
                    builder: (context, n) {
                      final titles = {
                        for (final p in asMaps(n.data?['purposes']))
                          p['id']: str(p['title']),
                      };
                      return TrCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: Column(
                          children: [
                            for (final (i, e) in purposes.entries.indexed) ...[
                              if (i > 0) const Divider(),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(titles[e.key] ?? e.key),
                                    ),
                                    const SizedBox(width: 8),
                                    e.value == true
                                        ? const Pill.ok('ยินยอม')
                                        : const Pill.muted('ไม่ยินยอม'),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
              TextButton(
                onPressed: () => scope.restart(fromConsent: true),
                child: const Text('แก้ไขความยินยอม'),
              ),
              const SectionHeader('เดโม'),
              TrCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'โหมดสาธิต',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        MockBadge(),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'รหัสเครื่อง: ${scope.api.deviceId}',
                      style: const TextStyle(color: Tr.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => scope.restart(),
                      child: const Text('เลือกผู้ใช้ตัวอย่างใหม่'),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: Tr.bad),
                      onPressed: _deleteAll,
                      child: const Text('ลบข้อมูลทั้งหมดของเครื่องนี้'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
