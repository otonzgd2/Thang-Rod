import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'common.dart';

const demoPersonaId = 'minburi-mother';

/// GET /v1/privacy/notice then POST /v1/me/consents, one purpose at a time.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key, required this.api, required this.onDone});

  final Api api;
  final VoidCallback onDone;

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  late Future<Map<String, dynamic>> _notice = widget.api.get(
    '/v1/privacy/notice',
  );
  final Map<String, bool> _chosen = {};
  bool _age = false;
  bool _sending = false;
  String? _error;

  Future<void> _submit(Map<String, dynamic> notice) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.api.send(
        'POST',
        '/v1/me/consents',
        body: {
          'noticeVersion': notice['version'],
          'ageConfirmed': _age,
          'purposes': {
            for (final p in asMaps(notice['purposes']))
              p['id'] as String: _chosen[p['id']] == true,
          },
        },
      );
      widget.onDone();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('ความยินยอม')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _notice,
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
                onRetry: () => setState(
                  () => _notice = widget.api.get('/v1/privacy/notice'),
                ),
              ),
            ],
          );
        }
        final notice = snap.requireData;
        final purposes = asMaps(notice['purposes']);
        final requiredOk = purposes
            .where((p) => p['required'] == true)
            .every((p) => _chosen[p['id']] == true);
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'ทางรอดใช้ข้อมูลของคุณตามวัตถุประสงค์ที่เลือกเท่านั้น',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (str(notice['note']) case final note?)
              Text(note, style: Theme.of(context).textTheme.bodySmall),
            for (final s in asMaps(notice['sections']))
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(str(s['title']) ?? ''),
                children: [Text(str(s['text']) ?? '')],
              ),
            const SectionTitle('เลือกวัตถุประสงค์'),
            for (final p in purposes)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _chosen[p['id']] == true,
                onChanged: (v) => setState(() => _chosen[p['id']] = v == true),
                title: Text(
                  '${str(p['title']) ?? p['id']}${p['required'] == true ? ' (จำเป็น)' : ''}',
                ),
                subtitle: Text(str(p['description']) ?? ''),
              ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _age,
              onChanged: (v) => setState(() => _age = v == true),
              title: const Text('อายุ 20 ปีขึ้นไป หรือผู้ปกครองยินยอมแล้ว'),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _sending || !_age || !requiredOk
                  ? null
                  : () => _submit(notice),
              child: const Text('ยินยอมและไปต่อ'),
            ),
          ],
        );
      },
    ),
  );
}

/// Preview the synthetic persona, then load it with or without mock ThaID.
/// GET /v1/demo/personas/{id}?sources=thaid previews without writing;
/// POST loads it (`sources=thaid` links mock ThaID, `sources=` skips it).
class PersonaScreen extends StatefulWidget {
  const PersonaScreen({super.key, required this.api, required this.onDone});

  final Api api;
  final VoidCallback onDone;

  @override
  State<PersonaScreen> createState() => _PersonaScreenState();
}

class _PersonaScreenState extends State<PersonaScreen> {
  late Future<Map<String, dynamic>> _preview = _fetch();
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _result;

  Future<Map<String, dynamic>> _fetch() =>
      widget.api.get('/v1/demo/personas/$demoPersonaId?sources=thaid');

  Future<void> _load({required bool thaid}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.send(
        'POST',
        '/v1/demo/personas/$demoPersonaId?sources=${thaid ? 'thaid' : ''}',
      );
      setState(() => _result = result);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('เลือกผู้ใช้ตัวอย่าง')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        FutureBuilder<Map<String, dynamic>>(
          future: _preview,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ErrorPanel(
                snap.error!,
                onRetry: () => setState(() => _preview = _fetch()),
              );
            }
            return _PersonaCard(data: snap.requireData);
          },
        ),
        const SizedBox(height: 12),
        if (_result == null) ...[
          FilledButton.icon(
            icon: const Icon(Icons.verified_user_outlined),
            onPressed: _loading ? null : () => _load(thaid: true),
            label: const Text('เชื่อม ThaID จำลองและใช้ผู้ใช้นี้'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _loading ? null : () => _load(thaid: false),
            child: const Text('ข้าม ThaID ใช้ผู้ใช้นี้โดยไม่เชื่อม'),
          ),
          const SizedBox(height: 4),
          const Text(
            'ThaID ในเดโมเป็นข้อมูลสมมติ ไม่ได้เชื่อมระบบจริง',
            style: TextStyle(fontSize: 12),
          ),
        ] else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text('โหลดผู้ใช้ตัวอย่างแล้ว')),
                      if (isMock(_result!['dataStatus'])) const MockBadge(),
                    ],
                  ),
                  if (str(_result!['label']) case final label?) Text(label),
                  if (asMap(_result!['identity']).isNotEmpty)
                    Text(
                      'เชื่อม ThaID จำลอง: '
                      '${str(asMap(asMap(_result!['identity'])['claims'])['name']) ?? ''} '
                      '${str(asMap(_result!['identity'])['pidMasked']) ?? ''}',
                    )
                  else
                    const Text('ไม่ได้เชื่อม ThaID'),
                ],
              ),
            ),
          ),
          FilledButton(
            onPressed: widget.onDone,
            child: const Text('เริ่มใช้งาน'),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton(
            onPressed: widget.onDone,
            child: const Text('ข้ามไปก่อน (ไม่มีข้อมูลตัวอย่าง)'),
          ),
        ],
      ],
    ),
  );
}

class _PersonaCard extends StatelessWidget {
  const _PersonaCard({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final profile = asMap(data['profile']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    str(profile['displayName']) ?? 'ผู้ใช้ตัวอย่าง',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (isMock(data['dataStatus'])) const MockBadge(),
              ],
            ),
            if (str(profile['district']) case final d?) Text('เขต: $d'),
            if (asStrings(profile['skills']).isNotEmpty)
              Text('ทักษะ: ${asStrings(profile['skills']).join(', ')}'),
            if (str(profile['hoursPerWeek']) case final h?)
              Text('เวลาว่าง: $h ชม./สัปดาห์'),
            for (final s in asMaps(data['sources']))
              Text(
                '${str(s['label']) ?? ''}: ${str(s['value']) ?? ''}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}
