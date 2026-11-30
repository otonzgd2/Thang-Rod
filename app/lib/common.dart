import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';

typedef UrlOpener = Future<bool> Function(Uri uri);

Future<bool> openExternalUrl(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

enum AppTab {
  home('หน้าแรก', Icons.home_outlined),
  chat('คุยกับ AI', Icons.chat_bubble_outline),
  opportunities('โอกาส', Icons.auto_awesome_outlined),
  plans('แผนของฉัน', Icons.assignment_outlined),
  account('บัญชี', Icons.account_circle_outlined);

  const AppTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Shared services for every screen: the API client, the URL opener and tab
/// navigation. Tests replace each of them.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.api,
    required this.openUrl,
    required this.goTo,
    required this.restart,
    required super.child,
  });

  final Api api;
  final UrlOpener openUrl;
  final void Function(AppTab tab) goTo;

  /// Returns to onboarding. `fromConsent` also asks for consent again.
  final void Function({bool fromConsent}) restart;

  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      api != oldWidget.api || openUrl != oldWidget.openUrl;
}

/// Only http/https links with a host are ever launched.
Uri? safeHttpUri(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  final uri = Uri.tryParse(value.trim());
  if (uri == null || !['http', 'https'].contains(uri.scheme)) return null;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  return uri;
}

Map<String, dynamic> asMap(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : const {};

List<Map<String, dynamic>> asMaps(Object? value) => value is List
    ? [
        for (final item in value)
          if (item is Map) item.cast<String, dynamic>(),
      ]
    : const [];

List<String> asStrings(Object? value) => value is List
    ? [
        for (final item in value)
          if (item is String && item.isNotEmpty) item,
      ]
    : const [];

String? str(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

bool isMock(Object? dataStatus) => dataStatus == 'mock';

String errorText(Object error) => switch (error) {
  ApiException(status: 404, code: 'NOT_FOUND') =>
    'ยังไม่มีข้อมูลส่วนนี้จาก API (${error.message})',
  ApiException() => error.message,
  _ => 'เกิดข้อผิดพลาด ลองใหม่อีกครั้ง',
};

String _number(num value) {
  final whole = value == value.roundToDouble();
  final text = whole ? value.round().toString() : value.toStringAsFixed(2);
  final parts = text.split('.');
  final digits = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return parts.length > 1 ? '$digits.${parts[1]}' : digits;
}

/// MoneyAmount from the API. AI never fills amounts, so an unknown basis or
/// missing value is always shown as pending.
String moneyAmountText(Object? amount) {
  final a = asMap(amount);
  final value = a['value'];
  final basis = a['basis'] ?? a['type'];
  if (value is! num || basis == 'none') return 'รอตรวจยอด';
  final unit = str(a['unit']) ?? 'บาท';
  final source = switch (basis) {
    'verified' => 'ยืนยันจากหน่วยงาน',
    'rate' => 'ตามอัตราที่ประกาศ',
    'calc' => 'คำนวณจากที่คุณแจ้ง',
    _ => null,
  };
  return [
    '${_number(value)} $unit',
    ?source,
  ].join(' · ');
}

/// Money on a listing (basis official/listing/none).
String? listingMoneyText(Object? money) {
  final m = asMap(money);
  if (m.isEmpty) return null;
  if (m['basis'] == 'none') return str(m['knownText']) ?? 'ไม่ระบุค่าตอบแทน';
  final min = m['min'], max = m['max'];
  final unit = str(m['unit']) ?? 'บาท';
  if (min is num && max is num && min != max) {
    return '${_number(min)}–${_number(max)} $unit';
  }
  if (min is num) return '${_number(min)} $unit';
  if (max is num) return 'ไม่เกิน ${_number(max)} $unit';
  return str(m['knownText']);
}

String moneyStatusText(Object? status) => switch (status) {
  'verified' => 'ยืนยันจากหน่วยงานแล้ว',
  'likely' => 'น่าจะเข้าเงื่อนไข',
  'check' => 'ควรตรวจต่อ',
  'need' => 'ต้องตอบคำถามเพิ่ม',
  'unlikely' => 'อาจไม่เข้าเงื่อนไข',
  final String other when other.isNotEmpty => other,
  _ => 'ควรตรวจต่อ',
};

String workModeText(Object? mode) => switch (mode) {
  'remote' => 'ทำจากบ้าน',
  'hybrid' => 'ผสม',
  'onsite' => 'ทำที่สถานที่',
  final String other when other.isNotEmpty => other,
  _ => '',
};

class MockBadge extends StatelessWidget {
  const MockBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF1D6),
      border: Border.all(color: const Color(0xFFB26A00)),
      borderRadius: BorderRadius.circular(4),
    ),
    child: const Text(
      'DEMO / MOCK',
      style: TextStyle(
        color: Color(0xFF7A4800),
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: TextStyle(color: c, fontSize: 12)),
    );
  }
}

/// A source link that launches only http/https and says plainly when the
/// source cannot be opened.
class SourceButton extends StatelessWidget {
  const SourceButton({
    super.key,
    required this.url,
    this.label = 'ดูต้นทาง',
    this.unavailable = false,
  });

  final Object? url;
  final String label;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    final uri = unavailable ? null : safeHttpUri(url);
    if (uri == null) {
      return const TextButton(
        onPressed: null,
        child: Text('ต้นทางยังเปิดไม่ได้'),
      );
    }
    return TextButton.icon(
      icon: const Icon(Icons.open_in_new, size: 16),
      label: Text(label),
      onPressed: () async {
        final messenger = ScaffoldMessenger.maybeOf(context);
        var ok = false;
        try {
          ok = await AppScope.of(context).openUrl(uri);
        } catch (_) {
          ok = false;
        }
        if (!ok) {
          messenger?.showSnackBar(
            const SnackBar(
              content: Text('เปิดต้นทางไม่ได้ ลองคัดลอกลิงก์ไปเปิดเอง'),
            ),
          );
        }
      },
    );
  }
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel(this.error, {super.key, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          errorText(error),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('ลองใหม่')),
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}
