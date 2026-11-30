// Contract-shaped fixtures (contracts/openapi.yaml 0.17.0) used only by tests
// while the API is built. Never shipped in the app or served as AI answers.
import 'package:money_anywhere/api.dart';

typedef Handler = Object Function(Object? body);

class Call {
  Call(this.method, this.path, this.body, this.headers);

  final String method;
  final String path;
  final Object? body;
  final Map<String, String> headers;

  @override
  String toString() => '$method $path';
}

/// Routes requests by "METHOD path" (path includes the query string). A list
/// of handlers is consumed one per call, the last one repeating.
class FakeApi extends Api {
  FakeApi(Map<String, Object> routes)
    : _routes = {
        for (final e in routes.entries)
          e.key: e.value is List ? List.of(e.value as List) : [e.value],
      },
      super(deviceId: 'device-test');

  final Map<String, List<Object?>> _routes;
  final List<Call> calls = [];

  void route(String key, Object value) =>
      _routes[key] = value is List ? List.of(value) : [value];

  List<Call> callsTo(String method, String prefix) => [
    for (final c in calls)
      if (c.method == method && c.path.startsWith(prefix)) c,
  ];

  @override
  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    Duration? timeout,
  }) async {
    calls.add(Call(method, path, body, headers));
    final queue = _routes['$method $path'];
    if (queue == null || queue.isEmpty) {
      throw ApiException(404, 'NOT_FOUND', 'no fixture for $method $path');
    }
    final next = queue.length > 1 ? queue.removeAt(0) : queue.first;
    final value = next is Handler ? next(body) : next;
    if (value is ApiException) throw value;
    return Map<String, dynamic>.from(value as Map);
  }
}

const noticeFixture = {
  'version': '1.0-draft',
  'note': 'ร่างเพื่อสาธิต',
  'sections': [
    {'title': 'เก็บอะไร', 'text': 'พื้นที่ ทักษะ เวลาว่าง'},
  ],
  'purposes': [
    {
      'id': 'core',
      'required': true,
      'title': 'ใช้ข้อมูลโปรไฟล์เพื่อหาโอกาสให้คุณ',
      'description': 'จำเป็นต่อการบันทึกโปรไฟล์',
    },
    {
      'id': 'ai',
      'required': false,
      'title': 'ส่งข้อมูลให้ AI ช่วยวิเคราะห์',
      'description': 'ไม่ส่งชื่อ',
    },
  ],
};

const consentGiven = {
  'noticeVersion': '1.0-draft',
  'needsRenewal': false,
  'current': {
    'id': 'c1',
    'noticeVersion': '1.0-draft',
    'ageConfirmed': true,
    'purposes': {'core': true, 'ai': true},
    'at': '2026-11-30T03:00:00.000Z',
  },
  'items': [],
};

const consentMissing = {
  'noticeVersion': '1.0-draft',
  'needsRenewal': true,
  'items': [],
};

const personaPreview = {
  'dataStatus': 'mock',
  'profile': {
    'displayName': 'แม่มีนบุรี (สมมติ)',
    'district': 'มีนบุรี',
    'skills': ['ทำอาหาร', 'ทำความสะอาด'],
    'hoursPerWeek': '20-40',
    'dataStatus': 'mock',
  },
  'sources': [
    {'field': 'identity', 'label': 'ThaID', 'value': 'นางมาลี สมมติ'},
  ],
};

const personaLoaded = {
  'persona': 'minburi-mother',
  'label': 'แม่มีนบุรี ประสบอุทกภัย (DEMO / MOCK)',
  'profile': {'displayName': 'แม่มีนบุรี (สมมติ)', 'district': 'มีนบุรี'},
  'facts': {'ageBand': 'ต่ำกว่า 60', 'pitchFloodEquipmentDamaged': true},
  'taskCount': 0,
  'dataStatus': 'mock',
};

const conversationFixture = {
  'conversationId': 'conv-1',
  'greeting': 'สวัสดีค่ะ เล่าเรื่องที่เกิดขึ้นได้เลย',
  'quickReplies': ['น้ำท่วมร้าน อยากหางานด้วย'],
};

const benefitTurn = {
  'aiStatus': 'ok',
  'aiInvocationId': 'inv-1',
  'reply': 'จากที่เล่ามา มีสิทธิที่ควรตรวจต่อ บ้านได้รับผลกระทบด้วยไหมคะ',
  'maskedText': 'ฉันชื่อ [ชื่อ] น้ำท่วมร้าน',
  'toolCalls': [
    {'tool': 'previewBenefits'},
  ],
  'pendingActions': [
    {
      'id': 'act-facts-1',
      'tool': 'update_facts',
      'label': 'บันทึกว่าบ้านได้รับผลกระทบจากน้ำท่วม',
    },
  ],
  'benefitLinks': [
    {
      'moneyId': 'demo_flood_equipment',
      'title': 'ค่าเครื่องมือประกอบอาชีพหลังน้ำท่วม (DEMO / MOCK)',
      'status': 'check',
      'amount': {'basis': 'none', 'note': 'รอตรวจยอดและเงื่อนไขกับหน่วยงาน'},
      'dataStatus': 'mock',
    },
  ],
  'memoryAdded': [],
  'quickReplies': ['ได้รับผลกระทบ', 'ไม่ได้รับผลกระทบ'],
};

Map<String, Object> jobLink(
  String id, {
  String dataStatus = 'mock',
  String? actionId,
  String? savedTaskId,
  String? sourceUrl = 'https://example.org/job',
  String sourceStatus = 'ok',
}) => {
  'opportunityId': id,
  'title': 'ผู้ช่วยครัว $id',
  'dataStatus': dataStatus,
  'district': 'มีนบุรี',
  'workMode': 'onsite',
  'money': {'basis': 'listing', 'min': 400, 'max': 500, 'unit': 'บาท/วัน'},
  'sourceUrl': ?sourceUrl,
  'sourceStatus': sourceStatus,
  'checkedAt': '2026-11-29T00:00:00.000Z',
  'actionId': ?actionId,
  'savedTaskId': ?savedTaskId,
};

Map<String, Object> jobTurn(
  List<Map<String, Object>> links, {
  String aiStatus = 'ok',
}) => {
  'aiStatus': aiStatus,
  'reply': 'พบงานครัวในมีนบุรี รายการที่มีป้าย DEMO / MOCK เป็นข้อมูลตัวอย่าง',
  'toolCalls': [
    {'tool': 'search_opportunities'},
  ],
  'jobSearch': {
    'district': 'มีนบุรี',
    'districtSource': 'text',
    'skills': ['ทำอาหาร'],
    'kitchenOnly': true,
    'resultCount': links.length,
  },
  'pendingActions': [
    for (final l in links)
      if (l['actionId'] case final String id)
        {'id': id, 'tool': 'create_task', 'label': 'บันทึก ${l['title']}'},
  ],
  'opportunityLinks': links,
  'memoryAdded': [],
};

/// An old reply shape: no opportunityLinks, benefitLinks or jobSearch.
const legacyTurn = {
  'aiStatus': 'fallback_rules',
  'reply': 'AI ไม่พร้อม ตอบด้วยกฎ: มีงานแม่บ้านหนึ่งรายการ',
  'toolCalls': [
    {'tool': 'search_opportunities'},
  ],
  'pendingActions': [
    {'id': 'act-legacy', 'tool': 'create_task', 'label': 'บันทึกงานแม่บ้านเข้าแผน'},
  ],
  'memoryAdded': [],
};

const factsConfirmed = {
  'ageBand': 'ต่ำกว่า 60',
  'pitchFloodEquipmentDamaged': true,
  'pitchFloodHomeDamaged': false,
  'work': null,
};

const moneyOverview = {
  'summary': {
    'monthly': 0,
    'once': 0,
    'allVerified': false,
    'counted': 0,
    'pending': 1,
  },
  'items': [
    {
      'id': 'demo_flood_equipment',
      'title': 'ค่าเครื่องมือประกอบอาชีพหลังน้ำท่วม (DEMO / MOCK)',
      'kind': 'once',
      'payer': 'กรุงเทพมหานคร',
      'status': 'check',
      'amount': {'basis': 'none', 'note': 'รอตรวจยอด'},
      'reasons': [],
      'rulesVersion': '2026-11-29',
      'dataStatus': 'mock',
    },
  ],
  'govLink': 'disabled',
};

const taxonomiesFixture = {
  'categories': [],
  'mapGroups': [],
  'skillGroups': [],
  'districts': [],
  'facts': {
    'pitchFloodEquipmentDamaged': {
      'question': 'อุปกรณ์ประกอบอาชีพเสียหายจากน้ำท่วมหรือไม่',
      'short': 'อุปกรณ์อาชีพเสียหาย',
    },
    'pitchFloodHomeDamaged': {
      'question': 'น้ำเข้าบ้านหรือไม่',
      'short': 'บ้านได้รับผลกระทบจากน้ำท่วม',
    },
  },
};

const taskFixture = {
  'id': 'task-1',
  'opportunityId': 'job-1',
  'title': 'ผู้ช่วยครัว job-1',
  'steps': ['โทรสอบถาม', 'ไปสมัคร'],
  'doneCount': 0,
  'status': 'active',
  'reportedBy': 'user',
};

/// Routes every shell tab needs on a fresh visit.
Map<String, Object> shellRoutes({
  Object facts = factsConfirmed,
  Object tasks = const {'items': []},
}) => {
  'GET /v1/me/consents': consentGiven,
  'GET /v1/me/profile': {
    'displayName': 'แม่มีนบุรี (สมมติ)',
    'district': 'มีนบุรี',
    'dataStatus': 'mock',
  },
  'GET /v1/me/facts': facts,
  'GET /v1/money': moneyOverview,
  'GET /v1/tasks': tasks,
  'GET /v1/taxonomies': taxonomiesFixture,
  'GET /v1/health': {'status': 'ok', 'commit': 'test-commit'},
  'POST /v1/ai/conversations': conversationFixture,
};
