import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'common.dart';
import 'details.dart';

const _chatTimeout = Duration(seconds: 45);
const maxOpportunityRows = 3;

String aiStatusText(Object? status) => switch (status) {
  'ok' => 'ตอบโดย AI',
  'fallback_rules' => 'AI ไม่พร้อม ตอบด้วยกฎ',
  'skipped_no_consent' => 'ไม่ได้ยินยอมใช้ AI ตอบด้วยกฎ',
  'guarded' => 'ตอบตามนโยบายผู้ช่วย',
  'unavailable' => 'AI ไม่พร้อมใช้งาน',
  _ => '',
};

String toolText(Object? tool) => switch (tool) {
  'search_opportunities' || 'searchJobs' => 'ค้นงาน',
  'previewBenefits' || 'preview_benefits' => 'ตรวจสิทธิเบื้องต้น',
  'searchBangkokServices' || 'search_bangkok_services' => 'ค้นบริการ กทม.',
  'readFacts' || 'read_facts' => 'อ่านข้อมูลที่ยืนยันแล้ว',
  final String other => other,
  _ => '',
};

enum ActionPhase { idle, busy, unknown, done, rejected, failed }

class ActionState {
  const ActionState(this.phase, {this.message, this.result});

  final ActionPhase phase;
  final String? message;
  final Map<String, dynamic>? result;

  bool get canPress =>
      phase == ActionPhase.idle || phase == ActionPhase.unknown;
}

class ChatMessage {
  ChatMessage.user(this.text) : fromUser = true, turn = const {};
  ChatMessage.assistant(this.turn)
    : fromUser = false,
      text = str(turn['reply']) ?? str(turn['greeting']) ?? '';

  final bool fromUser;
  final String text;
  final Map<String, dynamic> turn;
  String? maskedText;
}

/// Free chat with the assistant: POST /v1/ai/conversations, then messages and
/// action decisions. Every row comes from the current API response.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<ChatMessage> _messages = [];
  final Map<String, ActionState> _actions = {};
  String? _conversationId;
  Object? _openError;
  bool _opening = false;
  bool _sending = false;
  String? _sendError;

  Api get _api => AppScope.of(context).api;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_conversationId == null && !_opening && _openError == null) _open();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _opening = true;
      _openError = null;
    });
    try {
      final c = await _api.send(
        'POST',
        '/v1/ai/conversations',
        body: {'mode': 'free'},
        timeout: _chatTimeout,
      );
      final id = str(c['conversationId']);
      if (id == null) {
        throw const ApiException(
          200,
          'INVALID_RESPONSE',
          'API ไม่ได้ส่งรหัสบทสนทนา',
        );
      }
      _conversationId = id;
      _messages
        ..clear()
        ..add(ChatMessage.assistant(c));
    } catch (e) {
      _openError = e;
    }
    if (mounted) setState(() => _opening = false);
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    final id = _conversationId;
    if (text.isEmpty || id == null || _sending) return;
    final user = ChatMessage.user(text);
    setState(() {
      _sending = true;
      _sendError = null;
      _messages.add(user);
      if (preset == null) _input.clear();
    });
    _scrollDown();
    try {
      final turn = await _api.send(
        'POST',
        '/v1/ai/conversations/${Uri.encodeComponent(id)}/messages',
        body: {'text': text},
        timeout: _chatTimeout,
      );
      user.maskedText = str(turn['maskedText']);
      _messages.add(ChatMessage.assistant(turn));
    } on ApiException catch (e) {
      _messages.remove(user);
      if (preset == null && _input.text.isEmpty) _input.text = text;
      _sendError = e.outcomeUnknown
          ? 'ส่งไม่สำเร็จ (${e.message}) ลองส่งอีกครั้ง'
          : e.message;
    }
    if (mounted) setState(() => _sending = false);
    _scrollDown();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Retries reuse the same actionId so the server returns its first result.
  Future<void> _decide(String actionId, String decision) async {
    final id = _conversationId;
    if (id == null) return;
    setState(() => _actions[actionId] = const ActionState(ActionPhase.busy));
    ActionState next;
    try {
      final r = await _api.send(
        'POST',
        '/v1/ai/conversations/${Uri.encodeComponent(id)}/actions/${Uri.encodeComponent(actionId)}',
        body: {'decision': decision},
        timeout: _chatTimeout,
      );
      next = r['status'] == 'rejected'
          ? const ActionState(ActionPhase.rejected)
          : ActionState(ActionPhase.done, result: asMap(r['result']));
    } on ApiException catch (e) {
      next = e.outcomeUnknown
          ? const ActionState(
              ActionPhase.unknown,
              message: 'ยังไม่ทราบผล ลองยืนยันอีกครั้งได้ ระบบจะไม่บันทึกซ้ำ',
            )
          : e.status == 409
          ? ActionState(
              ActionPhase.failed,
              message: e.message.isNotEmpty
                  ? e.message
                  : 'ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก',
            )
          : e.status == 404
          ? ActionState(ActionPhase.failed, message: e.message)
          : ActionState(ActionPhase.idle, message: e.message);
    }
    if (mounted) setState(() => _actions[actionId] = next);
  }

  @override
  Widget build(BuildContext context) {
    if (_conversationId == null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_opening)
            const Center(child: CircularProgressIndicator())
          else if (_openError != null) ...[
            const Text('ยังเริ่มแชตไม่ได้'),
            ErrorPanel(_openError!, onRetry: _open),
            if (_openError case ApiException(code: 'CONSENT_REQUIRED'))
              TextButton(
                onPressed: () => AppScope.of(context).goTo(AppTab.account),
                child: const Text('ไปตั้งค่าความยินยอม ›'),
              ),
          ],
        ],
      );
    }
    final last = _messages.lastWhere(
      (m) => !m.fromUser,
      orElse: () => ChatMessage.assistant(const {}),
    );
    final quick = _sending ? const <String>[] : asStrings(last.turn['quickReplies']);
    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            children: [
              for (final m in _messages)
                m.fromUser
                    ? _UserBubble(message: m)
                    : AssistantTurn(
                        turn: m.turn,
                        text: m.text,
                        actions: _actions,
                        onDecide: _decide,
                      ),
              if (_sending)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('กำลังหาคำตอบ…'),
                ),
              if (_sendError != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    _sendError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (quick.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final q in quick)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(label: Text(q), onPressed: () => _send(q)),
                  ),
              ],
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('chat-input'),
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      hintText: 'พิมพ์เรื่องที่อยากถาม',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton(
                  tooltip: 'ส่ง',
                  icon: const Icon(Icons.send),
                  onPressed: _sending ? null : _send,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(12),
      constraints: const BoxConstraints(maxWidth: 320),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(message.text),
          if (message.maskedText != null &&
              message.maskedText != message.text) ...[
            const SizedBox(height: 4),
            Text(
              'ส่งให้ AI แบบปิดบังข้อมูลส่วนตัว: ${message.maskedText}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    ),
  );
}

/// One AgentTurn: reply, status, filters, benefit cards, job rows and the
/// remaining pending actions. Old turns without the newer fields still show.
class AssistantTurn extends StatelessWidget {
  const AssistantTurn({
    super.key,
    required this.turn,
    required this.text,
    required this.actions,
    required this.onDecide,
  });

  final Map<String, dynamic> turn;
  final String text;
  final Map<String, ActionState> actions;
  final Future<void> Function(String actionId, String decision) onDecide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = aiStatusText(turn['aiStatus']);
    final tools = {
      for (final t in asMaps(turn['toolCalls']))
        if (toolText(t['tool']) case final s when s.isNotEmpty) s,
    };
    final jobs = asMaps(
      turn['opportunityLinks'],
    ).where((l) => str(l['opportunityId']) != null).take(maxOpportunityRows).toList();
    // Save actions shown inside a displayed row are not repeated below it.
    final linkedActions = {for (final l in jobs) ?str(l['actionId'])};
    final pending = [
      for (final a in asMaps(turn['pendingActions']))
        if (str(a['id']) case final id? when !linkedActions.contains(id)) a,
    ];
    final benefits = asMaps(turn['benefitLinks']);
    final search = asMap(turn['jobSearch']);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 360),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: StatusChip(
                  status,
                  color: turn['aiStatus'] == 'ok' ? null : Colors.brown,
                ),
              ),
            if (text.isNotEmpty) Text(text),
            if (tools.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'ใช้เครื่องมือ: ${tools.join(', ')}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (search.isNotEmpty) _JobSearchChips(search: search),
            for (final b in benefits) BenefitCard(link: b),
            for (final j in jobs)
              OpportunityRow(
                link: j,
                action: str(j['actionId']) == null
                    ? null
                    : actions[j['actionId']] ??
                          const ActionState(ActionPhase.idle),
                onSave: str(j['actionId']) == null
                    ? null
                    : () => onDecide(j['actionId'] as String, 'confirm'),
              ),
            for (final a in pending)
              PendingActionTile(
                action: a,
                state:
                    actions[a['id']] ?? const ActionState(ActionPhase.idle),
                onDecide: (d) => onDecide(a['id'] as String, d),
              ),
            for (final p in asMaps(turn['planLinks']))
              TextButton(
                onPressed: () => AppScope.of(context).goTo(AppTab.plans),
                child: Text('แผน: ${str(p['title']) ?? ''} ›'),
              ),
          ],
        ),
      ),
    );
  }
}

class _JobSearchChips extends StatelessWidget {
  const _JobSearchChips({required this.search});

  final Map<String, dynamic> search;

  @override
  Widget build(BuildContext context) {
    final skills = {
      ...asStrings(search['skills']),
      ?str(search['skill']),
    };
    final labels = [
      if (str(search['district']) case final d?)
        'เขต $d${search['districtSource'] == 'profile' ? ' (จากโปรไฟล์)' : ''}',
      if (search['kitchenOnly'] == true) 'งานครัวเท่านั้น',
      ...skills,
      ?str(search['jobType']),
      if (workModeText(search['workMode']) case final w when w.isNotEmpty) w,
      ?str(search['shift']),
      if (search['resultCount'] is num) 'พบ ${search['resultCount']} รายการ',
    ];
    if (labels.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final l in labels) StatusChip(l, color: Colors.teal),
        ],
      ),
    );
  }
}

/// benefitLinks are leads to check, never confirmed entitlements.
class BenefitCard extends StatelessWidget {
  const BenefitCard({super.key, required this.link});

  final Map<String, dynamic> link;

  @override
  Widget build(BuildContext context) {
    final id = str(link['moneyId']);
    final title = str(link['title']) ?? '';
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: InkWell(
        onTap: id == null
            ? null
            : () => pushScoped(
                context,
                MoneyDetailScreen(moneyId: id, title: title),
              ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  const StatusChip('สิทธิที่ควรตรวจต่อ', color: Colors.brown),
                  if (isMock(link['dataStatus'])) const MockBadge(),
                ],
              ),
              const SizedBox(height: 4),
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              Text(
                '${moneyStatusText(link['status'])} · ยอด: ${moneyAmountText(link['amount'])}',
              ),
              const Text(
                'ยังไม่ยืนยันสิทธิ ต้องตรวจเงื่อนไขกับหน่วยงาน',
                style: TextStyle(fontSize: 12),
              ),
              if (id != null)
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text('ดูรายละเอียด ›'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class OpportunityRow extends StatelessWidget {
  const OpportunityRow({
    super.key,
    required this.link,
    required this.action,
    required this.onSave,
  });

  final Map<String, dynamic> link;
  final ActionState? action;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final id = link['opportunityId'] as String;
    final place = workModeText(link['workMode']) == 'ทำจากบ้าน'
        ? 'ทำจากบ้าน'
        : str(link['district']);
    final money = listingMoneyText(link['money']);
    final checked = str(link['checkedAt']);
    final savedTaskId = str(link['savedTaskId']);
    final a = action;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    str(link['title']) ?? id,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (isMock(link['dataStatus']))
                  const MockBadge()
                else if (link['dataStatus'] == 'curated' && checked != null)
                  StatusChip('ตรวจแล้ว ${checked.split('T').first}'),
              ],
            ),
            if (place != null) Text(place),
            if (money != null) Text('ค่าจ้างตามประกาศ: $money'),
            Wrap(
              spacing: 4,
              children: [
                SourceButton(
                  url: link['sourceUrl'],
                  unavailable: link['sourceStatus'] == 'unavailable',
                ),
                TextButton(
                  onPressed: () => pushScoped(
                    context,
                    OpportunityDetailScreen(opportunityId: id),
                  ),
                  child: const Text('ดูรายละเอียด'),
                ),
              ],
            ),
            if (savedTaskId != null && a?.phase != ActionPhase.done)
              TextButton(
                onPressed: () => AppScope.of(context).goTo(AppTab.plans),
                child: const Text('บันทึกไว้แล้ว · ดูแผน ›'),
              )
            else if (a != null && onSave != null)
              _ActionOutcome(
                state: a,
                confirmLabel: 'บันทึกเข้าแผน',
                onConfirm: onSave!,
                doneTab: AppTab.plans,
                doneText: 'บันทึกในแผนของฉันแล้ว',
                doneLink: 'ดูแผนของฉัน ›',
              ),
          ],
        ),
      ),
    );
  }
}

class PendingActionTile extends StatelessWidget {
  const PendingActionTile({
    super.key,
    required this.action,
    required this.state,
    required this.onDecide,
  });

  final Map<String, dynamic> action;
  final ActionState state;
  final void Function(String decision) onDecide;

  @override
  Widget build(BuildContext context) {
    final facts = action['tool'] == 'update_facts';
    return Card(
      margin: const EdgeInsets.only(top: 8),
      color: const Color(0xFFF6F8FF),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              str(action['label']) ?? 'ยืนยันรายการนี้',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (facts)
              const Text(
                'ยังไม่บันทึกจนกว่าคุณกดยืนยัน',
                style: TextStyle(fontSize: 12),
              ),
            _ActionOutcome(
              state: state,
              confirmLabel: 'ยืนยัน',
              onConfirm: () => onDecide('confirm'),
              onReject: () => onDecide('reject'),
              doneTab: facts ? AppTab.home : AppTab.plans,
              doneText: facts ? 'บันทึกข้อมูลแล้ว' : 'บันทึกในแผนของฉันแล้ว',
              doneLink: facts ? 'ดูที่หน้าแรก ›' : 'ดูแผนของฉัน ›',
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionOutcome extends StatelessWidget {
  const _ActionOutcome({
    required this.state,
    required this.confirmLabel,
    required this.onConfirm,
    required this.doneTab,
    required this.doneText,
    required this.doneLink,
    this.onReject,
  });

  final ActionState state;
  final String confirmLabel;
  final VoidCallback onConfirm;
  final VoidCallback? onReject;
  final AppTab doneTab;
  final String doneText;
  final String doneLink;

  @override
  Widget build(BuildContext context) {
    switch (state.phase) {
      case ActionPhase.done:
        return Row(
          children: [
            Flexible(child: Text(doneText)),
            TextButton(
              onPressed: () => AppScope.of(context).goTo(doneTab),
              child: Text(doneLink),
            ),
          ],
        );
      case ActionPhase.rejected:
        return const Text('ไม่ได้บันทึก ข้อมูลเดิมไม่เปลี่ยน');
      case ActionPhase.failed:
        return Text(
          state.message ?? 'ทำรายการไม่ได้',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        );
      case ActionPhase.idle:
      case ActionPhase.busy:
      case ActionPhase.unknown:
        final busy = state.phase == ActionPhase.busy;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.message != null)
              Text(
                state.message!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: busy ? null : onConfirm,
                  child: Text(busy ? 'กำลังบันทึก…' : confirmLabel),
                ),
                if (onReject != null)
                  OutlinedButton(
                    onPressed: busy ? null : onReject,
                    child: const Text('ไม่ใช่'),
                  ),
              ],
            ),
          ],
        );
    }
  }
}
