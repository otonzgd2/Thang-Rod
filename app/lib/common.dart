import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'theme.dart';

export 'theme.dart';

typedef UrlOpener = Future<bool> Function(Uri uri);

/// Large text switch from the account tab; StarterApp scales every screen by 1.3 when on.
final largeText = ValueNotifier<bool>(false);

Future<bool> openExternalUrl(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Tab order and icons follow the reference icon list (house /
/// message-circle / sparkles / clipboard-list / circle-user).
enum AppTab {
  home('หน้าแรก', Icons.home_outlined, Icons.home),
  chat('คุยกับ AI', Icons.chat_bubble_outline, Icons.chat_bubble),
  opportunities('โอกาส', Icons.auto_awesome_outlined, Icons.auto_awesome),
  plans('แผนของฉัน', Icons.assignment_outlined, Icons.assignment),
  account('บัญชี', Icons.account_circle_outlined, Icons.account_circle);

  const AppTab(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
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
    required this.chatDraft,
    required super.child,
  });

  final Api api;
  final UrlOpener openUrl;
  final void Function(AppTab tab) goTo;

  /// Returns to onboarding. `fromConsent` also asks for consent again.
  final void Function({bool fromConsent}) restart;

  /// Text typed into the home "ถาม AI" box. The chat tab puts it in its input;
  /// the user still presses send.
  final ValueNotifier<String?> chatDraft;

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
  final String s => s,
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
  return ['${_number(value)} $unit', ?source].join(' · ');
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

/// Mock disclosure pill (.pill in the reference mockups).
class MockBadge extends StatelessWidget {
  const MockBadge({super.key, this.onDark = false});

  /// Higher contrast version for blue headers.
  final bool onDark;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: onDark ? Colors.white : Tr.mockBg,
      borderRadius: BorderRadius.circular(10),
    ),
    child: const Text(
      'DEMO / MOCK',
      style: TextStyle(
        color: Tr.mockFg,
        fontSize: 11,
        fontWeight: FontWeight.w700,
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
    final c = color ?? Tr.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Status pill for a MoneyItem/benefitLink status. Never claims eligibility
/// is confirmed unless the API says `verified`.
Widget moneyStatusPill(Object? status) {
  final text = moneyStatusText(status);
  return switch (status) {
    'verified' || 'likely' => Pill.ok(text),
    'unlikely' => Pill.muted(text),
    _ => Pill.warn(text),
  };
}

/// Illustration from the reference set for a benefit. Picks by the id/title
/// the API returns; unknown items use a generic government-aid picture.
String benefitAsset(Map<String, dynamic> item) {
  final key = '${item['moneyId'] ?? item['id'] ?? ''} ${item['title'] ?? ''}';
  if (RegExp(r'flood|น้ำท่วม|อุทกภัย').hasMatch(key)) {
    return 'assets/thang-rot/ref/icon_flooded.webp';
  }
  if (RegExp(r'senior|old_age|ผู้สูงอายุ').hasMatch(key)) {
    return 'assets/thang-rot/ref/icon_senior.webp';
  }
  if (RegExp(r'low_income|welfare|บัตรสวัสดิการ|รายได้น้อย').hasMatch(key)) {
    return 'assets/thang-rot/ref/icon_low_income.webp';
  }
  return 'assets/thang-rot/ref/icon_government_aid.webp';
}

/// Icon for a job by its skills/title (reference uses timer/briefcase).
IconData jobIcon(Map<String, dynamic> item) {
  final text = '${item['title'] ?? ''} ${asStrings(item['skills']).join(' ')}';
  if (RegExp(r'ครัว|อาหาร|ทำอาหาร|cook').hasMatch(text)) {
    return Icons.restaurant_outlined;
  }
  if (RegExp(r'แม่บ้าน|ทำความสะอาด|clean').hasMatch(text)) {
    return Icons.cleaning_services_outlined;
  }
  if (RegExp(r'รายวัน|พาร์ต|part').hasMatch(text)) return Icons.timer_outlined;
  return Icons.work_outline;
}

/// Marks a future's error as handled so a FutureBuilder that is built later
/// (for example lower in a lazy list) still receives it without the error
/// escaping as unhandled.
Future<T> tracked<T>(Future<T> future) => future..ignore();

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
      icon: const Icon(Icons.north_east, size: 16),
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
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.symmetric(vertical: 6),
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
    decoration: BoxDecoration(
      color: Tr.warnBg,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              error is ApiException && (error as ApiException).status == 0
                  ? Icons.wifi_off
                  : Icons.error_outline,
              size: 18,
              color: Tr.warn,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                errorText(error),
                style: const TextStyle(color: Tr.warn),
              ),
            ),
          ],
        ),
        if (onRetry != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: onRetry, child: const Text('ลองใหม่')),
          )
        else
          const SizedBox(height: 6),
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      text,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
    ),
  );
}
