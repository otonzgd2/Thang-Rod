import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'common.dart';
import 'details.dart';
import 'voice.dart';

/// Device speech recognizer for the chat mic (Thai by default). Created on first use.
final SpeechInput _speech = DeviceSpeechInput();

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
  ValueNotifier<String?>? _draft;

  Api get _api => AppScope.of(context).api;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final draft = AppScope.of(context).chatDraft;
    if (_draft != draft) {
      _draft?.removeListener(_takeDraft);
      _draft = draft..addListener(_takeDraft);
      _takeDraft();
    }
    if (_conversationId == null && !_opening && _openError == null) _open();
  }

  /// Text from the home "ถาม AI" box goes into the input; nothing is sent.
  void _takeDraft() {
    final text = _draft?.value;
    if (text == null || text.isEmpty) return;
    _input.text = text;
    _draft!.value = null;
  }

  @override
  void dispose() {
    _draft?.removeListener(_takeDraft);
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
      _actions.clear();
      _messages
        ..clear()
        ..add(ChatMessage.assistant(c));
    } catch (e) {
      _openError = e;
    }
    if (mounted) setState(() => _opening = false);
  }

  void _restartChat() {
    setState(() {
      _conversationId = null;
      _sendError = null;
    });
    _open();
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
    _scrollToEnd();
    var added = false;
    try {
      final turn = await _api.send(
        'POST',
        '/v1/ai/conversations/${Uri.encodeComponent(id)}/messages',
        body: {'text': text},
        timeout: _chatTimeout,
      );
      user.maskedText = str(turn['maskedText']);
      _messages.add(ChatMessage.assistant(turn));
      added = true;
    } on ApiException catch (e) {
      _messages.remove(user);
      if (preset == null && _input.text.isEmpty) _input.text = text;
      _sendError = e.outcomeUnknown
          ? 'ส่งไม่สำเร็จ (${e.message}) ลองส่งอีกครั้ง'
          : e.message;
    }
    if (mounted) setState(() => _sending = false);
    // Show the start of the new reply so its cards are read top-down.
    if (added) _scrollToReply();
  }

  void _scrollToEnd() {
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

  final _lastReplyKey = GlobalKey();

  void _scrollToReply() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _lastReplyKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 250),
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
  Widget build(BuildContext context) => Column(
    children: [
      BlueHeader(
        title: 'คุยกับ AI',
        trailing: _conversationId == null
            ? null
            : FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Tr.primary,
                  minimumSize: const Size(0, 44),
                ),
                onPressed: _sending ? null : _restartChat,
                icon: const Icon(Icons.refresh, size: 20),
                label: const Text('เริ่มใหม่'),
              ),
      ),
      Expanded(child: _body()),
    ],
  );

  Widget _body() {
    if (_conversationId == null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_opening)
            const Center(child: CircularProgressIndicator())
          else if (_openError != null) ...[
            const Text(
              'ยังเริ่มแชตไม่ได้',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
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
    final quick = _sending
        ? const <String>[]
        : asStrings(last.turn['quickReplies']);
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2F7),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text(
                    'ผลเป็นการตรวจเบื้องต้น ไม่รับประกันว่าจะได้เงินหรืองาน '
                    'ต้องยืนยันกับหน่วยงาน',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Tr.muted, fontSize: 13),
                  ),
                ),
                for (final m in _messages)
                  m.fromUser
                      ? _UserBubble(message: m)
                      : AssistantTurn(
                          key: identical(m, last) ? _lastReplyKey : null,
                          turn: m.turn,
                          text: m.text,
                          actions: _actions,
                          onDecide: _decide,
                        ),
                if (_sending)
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'กำลังหาคำตอบ…',
                          style: TextStyle(color: Tr.muted),
                        ),
                      ],
                    ),
                  ),
                if (_sendError != null) ErrorPanel(_sendError!),
              ],
            ),
          ),
        ),
        if (quick.isNotEmpty)
          SizedBox(
            height: 50,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final q in quick)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, bottom: 6),
                    child: ActionChip(
                      label: Text(q),
                      onPressed: () => _send(q),
                    ),
                  ),
              ],
            ),
          ),
        _Composer(
          controller: _input,
          sending: _sending,
          onSend: () => _send(),
        ),
      ],
    );
  }
}

/// Rounded input with a dark round send button (reference chat composer).
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('chat-input'),
            controller: controller,
            minLines: 1,
            maxLines: 4,
            maxLength: 1000,
            decoration: const InputDecoration(
              hintText: 'พิมพ์ตอบ หรือถามเรื่องเงินและงาน',
              counterText: '',
            ),
            onSubmitted: (_) => onSend(),
          ),
        ),
        const SizedBox(width: 4),
        MicButton(controller: controller, speech: _speech, enabled: !sending),
        const SizedBox(width: 6),
        SizedBox(
          width: 52,
          height: 52,
          child: IconButton.filled(
            tooltip: 'ส่ง',
            style: IconButton.styleFrom(
              backgroundColor: Tr.cta,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.send),
            onPressed: sending ? null : onSend,
          ),
        ),
      ],
    ),
  );
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      constraints: const BoxConstraints(maxWidth: 300),
      decoration: const BoxDecoration(
        color: Color(0xFF2350D2),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
          bottomLeft: Radius.circular(20),
          bottomRight: Radius.circular(6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            message.text,
            style: const TextStyle(color: Colors.white, fontSize: 16),
          ),
          if (message.maskedText != null &&
              message.maskedText != message.text) ...[
            const SizedBox(height: 6),
            Text(
              'ส่งให้ AI แบบปิดบังข้อมูลส่วนตัว: ${message.maskedText}',
              style: const TextStyle(color: Color(0xFFDBE6FB), fontSize: 12),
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
    final status = aiStatusText(turn['aiStatus']);
    final tools = {
      for (final t in asMaps(turn['toolCalls']))
        if (toolText(t['tool']) case final s when s.isNotEmpty) s,
    };
    final jobs = asMaps(turn['opportunityLinks'])
        .where((l) => str(l['opportunityId']) != null)
        .take(maxOpportunityRows)
        .toList();
    // Save actions shown inside a displayed row are not repeated below it.
    final linkedActions = {for (final l in jobs) ?str(l['actionId'])};
    final pending = [
      for (final a in asMaps(turn['pendingActions']))
        if (str(a['id']) case final id? when !linkedActions.contains(id)) a,
    ];
    final benefits = asMaps(turn['benefitLinks']);
    final search = asMap(turn['jobSearch']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                const AppLogo(size: 30),
                const SizedBox(width: 8),
                const Text(
                  'ทางรอด AI',
                  style: TextStyle(
                    color: Tr.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (status.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: StatusChip(
                      status,
                      color: turn['aiStatus'] == 'ok' ? Tr.primary : Tr.warn,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(6),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(20),
              ),
              boxShadow: Tr.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (text.isNotEmpty)
                  Text(text, style: const TextStyle(fontSize: 16, height: 1.45)),
                if (tools.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'ใช้เครื่องมือ: ${tools.join(', ')}',
                      style: const TextStyle(color: Tr.muted, fontSize: 12),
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
                        actions[a['id']] ??
                        const ActionState(ActionPhase.idle),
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
        ],
      ),
    );
  }
}

class _JobSearchChips extends StatelessWidget {
  const _JobSearchChips({required this.search});

  final Map<String, dynamic> search;

  @override
  Widget build(BuildContext context) {
    final skills = {...asStrings(search['skills']), ?str(search['skill'])};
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
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [for (final l in labels) Pill(l)],
      ),
    );
  }
}

/// Inner card inside a bot bubble (reference chat-03).
class _InnerCard extends StatelessWidget {
  const _InnerCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFD),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Tr.line),
    ),
    child: child,
  );
}

/// benefitLinks are leads to check, never confirmed entitlements.
class BenefitCard extends StatelessWidget {
  const BenefitCard({super.key, required this.link});

  final Map<String, dynamic> link;

  @override
  Widget build(BuildContext context) {
    final id = str(link['moneyId']);
    final title = str(link['title']) ?? '';
    return _InnerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(asset: benefitAsset(link), size: 64),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        const StatusChip(
                          'สิทธิที่ควรตรวจต่อ',
                          color: Tr.warn,
                        ),
                        if (isMock(link['dataStatus'])) const MockBadge(),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${moneyStatusText(link['status'])} · ยอด: ${moneyAmountText(link['amount'])}',
                      style: const TextStyle(
                        color: Tr.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'ยังไม่ยืนยันสิทธิ ต้องตรวจเงื่อนไขกับหน่วยงาน',
            style: TextStyle(fontSize: 12, color: Tr.muted),
          ),
          if (id != null) ...[
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
              ),
              onPressed: () => pushScoped(
                context,
                MoneyDetailScreen(moneyId: id, title: title),
              ),
              child: const Text('ดูรายละเอียด ›'),
            ),
            const SizedBox(height: 8),
            _SaveBenefitButton(moneyId: id),
          ],
        ],
      ),
    );
  }
}

/// Saves a benefit lead as a plan through POST /v1/tasks {moneyId}.
/// The server returns the same task for a repeat save, so retrying is safe.
class _SaveBenefitButton extends StatefulWidget {
  const _SaveBenefitButton({required this.moneyId});

  final String moneyId;

  @override
  State<_SaveBenefitButton> createState() => _SaveBenefitButtonState();
}

class _SaveBenefitButtonState extends State<_SaveBenefitButton> {
  bool _busy = false;
  bool _saved = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).api.send(
        'POST',
        '/v1/tasks',
        body: {'moneyId': widget.moneyId},
      );
      _saved = true;
    } on ApiException catch (e) {
      _error = e.outcomeUnknown
          ? 'ยังไม่ทราบผล ลองบันทึกอีกครั้งได้ ระบบจะไม่บันทึกซ้ำ'
          : e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_saved) {
      return TextButton(
        key: Key('benefit-saved-${widget.moneyId}'),
        onPressed: () => AppScope.of(context).goTo(AppTab.plans),
        child: const Text('บันทึกในแผนของฉันแล้ว · ดูแผน ›'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          key: Key('benefit-save-${widget.moneyId}'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
          ),
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'กำลังบันทึก…' : 'บันทึกเข้าแผน'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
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
    final id = link['opportunityId'] as String;
    final place = workModeText(link['workMode']) == 'ทำจากบ้าน'
        ? 'ทำจากบ้าน'
        : str(link['district']);
    final money = listingMoneyText(link['money']);
    final checked = str(link['checkedAt']);
    final savedTaskId = str(link['savedTaskId']);
    final a = action;
    return _InnerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon: jobIcon(link), size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      str(link['title']) ?? id,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (money != null)
                      Text(
                        'ค่าจ้างตามประกาศ: $money',
                        style: const TextStyle(
                          color: Tr.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (place != null)
                          Text(
                            place,
                            style: const TextStyle(
                              color: Tr.muted,
                              fontSize: 13,
                            ),
                          ),
                        if (isMock(link['dataStatus']))
                          const MockBadge()
                        else if (link['dataStatus'] == 'curated' &&
                            checked != null)
                          StatusChip('ตรวจแล้ว ${checked.split('T').first}'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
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
            TextButton.icon(
              icon: const Icon(Icons.check_circle, color: Tr.ok, size: 18),
              onPressed: () => AppScope.of(context).goTo(AppTab.plans),
              label: const Text('บันทึกไว้แล้ว · ดูแผน ›'),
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
    );
  }
}

/// Confirmation card for a pending action. Nothing is written until the user
/// presses confirm.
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
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Tr.primaryLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                facts ? Icons.fact_check_outlined : Icons.bolt,
                color: Tr.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  str(action['label']) ?? 'ยืนยันรายการนี้',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (facts)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(Icons.lock_outline, size: 15, color: Tr.muted),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'ยังไม่บันทึกจนกว่าคุณกดยืนยัน',
                      style: TextStyle(fontSize: 12, color: Tr.muted),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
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
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(Icons.check_circle, color: Tr.ok, size: 20),
            const SizedBox(width: 6),
            Text(
              doneText,
              style: const TextStyle(
                color: Tr.ok,
                fontWeight: FontWeight.w700,
              ),
            ),
            TextButton(
              onPressed: () => AppScope.of(context).goTo(doneTab),
              child: Text(doneLink),
            ),
          ],
        );
      case ActionPhase.rejected:
        return const Text(
          'ไม่ได้บันทึก ข้อมูลเดิมไม่เปลี่ยน',
          style: TextStyle(color: Tr.muted),
        );
      case ActionPhase.failed:
        return Text(
          state.message ?? 'ทำรายการไม่ได้',
          style: const TextStyle(color: Tr.bad, fontWeight: FontWeight.w700),
        );
      case ActionPhase.idle:
      case ActionPhase.busy:
      case ActionPhase.unknown:
        final busy = state.phase == ActionPhase.busy;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  state.message!,
                  style: const TextStyle(color: Tr.warn),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: busy ? null : onConfirm,
                    child: Text(busy ? 'กำลังบันทึก…' : confirmLabel),
                  ),
                ),
                if (onReject != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy ? null : onReject,
                      child: const Text('ไม่ใช่'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        );
    }
  }
}
