// Visual language taken from the reference design of the earlier ทางรอด
// project (docs/handoff/thang-rot-ui-refresh.md, docs/mockups/index.html,
// docs/mockups/gov-services.html and docs/mockups/screenshots/ in
// otonzgd2/Money-Anywhere). Only colours, spacing and layout were used as a
// reference; the widgets here are written for this repository.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// CSS custom properties from the reference mockups (:root).
abstract final class Tr {
  static const primary = Color(0xFF0B4FD6); // --p
  static const primaryDark = Color(0xFF0A3A9E); // --pd
  static const primaryLight = Color(0xFFE8F0FF); // --pl
  static const sky = Color(0xFF6FD0FB); // --sky
  static const cta = Color(0xFF0A2A6B); // --cta
  static const gold = Color(0xFFF5B301); // --gold
  static const ink = Color(0xFF0F172A); // --ink
  static const muted = Color(0xFF64748B); // --mut
  static const bg = Color(0xFFF4F7FC); // --bg
  static const line = Color(0xFFE6EBF2); // --line
  static const edge = Color(0xFFD5DDE8); // --edge
  static const warn = Color(0xFFB45309); // --warn
  static const warnBg = Color(0xFFFFF7E6); // --warnbg
  static const bad = Color(0xFFB42318); // --bad
  static const badBg = Color(0xFFFDECEA); // --badbg
  static const ok = Color(0xFF1E7B3A);
  static const okBg = Color(0xFFE3F6E8);
  static const mockFg = Color(0xFF9A3412); // .pill
  static const mockBg = Color(0xFFFFEDD5);

  static const radius = 18.0;

  /// .hero gradient.
  static const heroGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [primary, Color(0xFF2B74EE), Color(0xFF69B4F6), Color(0xFFA6D5FA)],
    stops: [0, .38, .78, 1],
  );

  /// Rounded blue header used by the chat, opportunity and plan tabs.
  static const headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2350D2), Color(0xFF3F7FE8)],
  );

  static const cardShadow = [
    BoxShadow(color: Color(0x0F0F172A), blurRadius: 10, offset: Offset(0, 2)),
  ];

  static const logo = 'assets/thang-rot/app-logo-v2.png';
  static const font = 'IBMPlexSansThai';
  static const fontFallback = 'GoogleSans';
  static const thaidLogo = 'assets/thang-rot/thaid.png';
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Tr.primary,
    primary: Tr.primary,
    onPrimary: Colors.white,
    surface: Colors.white,
    error: Tr.bad,
  );
  const stadium = StadiumBorder();
  // Reference font stack: "IBM Plex Sans Thai", "Google Sans". Plex has static
  // 400/500/600/700 faces, so every FontWeight in the app renders as drawn;
  // Google Sans is the fallback for any glyph Plex does not cover.
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Tr.font,
    fontFamilyFallback: const [Tr.fontFallback],
  );
  final text = base.textTheme.apply(bodyColor: Tr.ink, displayColor: Tr.ink);
  return base.copyWith(
    scaffoldBackgroundColor: Tr.bg,
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 15,
      ),
      bodySmall: text.bodySmall?.copyWith(color: Tr.muted),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Tr.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Tr.ink,
      elevation: 0,
      titleTextStyle: TextStyle(
        color: Tr.ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      systemOverlayStyle: SystemUiOverlayStyle.dark,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tr.radius),
        side: const BorderSide(color: Tr.line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Tr.cta,
        foregroundColor: Colors.white,
        disabledBackgroundColor: Tr.edge,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: stadium,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Tr.cta,
        backgroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        side: const BorderSide(color: Tr.edge),
        shape: stadium,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Tr.primary,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Tr.primaryLight,
      selectedColor: Tr.primary,
      labelStyle: const TextStyle(
        color: Tr.primary,
        fontWeight: FontWeight.w700,
      ),
      secondaryLabelStyle: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
      ),
      side: BorderSide.none,
      shape: stadium,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: Tr.edge),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: Tr.edge, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: Tr.primary, width: 1.5),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          color: s.contains(WidgetState.selected) ? Tr.cta : Tr.muted,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w400,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 26,
          color: s.contains(WidgetState.selected) ? Tr.cta : Tr.muted,
        ),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Tr.primary : null,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
    dividerTheme: const DividerThemeData(color: Tr.line, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Tr.primary,
      linearTrackColor: Tr.line,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// White card with the reference radius and soft shadow (.card).
class TrCard extends StatelessWidget {
  const TrCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.only(bottom: 12),
    this.onTap,
    this.color = Colors.white,
    this.border = true,
  });

  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final VoidCallback? onTap;
  final Color color;
  final bool border;

  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(Tr.radius),
      border: border ? Border.all(color: Tr.line) : null,
      boxShadow: Tr.cardShadow,
    ),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(Tr.radius),
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

/// Blue rounded header used at the top of each tab and detail page. A back
/// button appears when [onBack] is set.
class BlueHeader extends StatelessWidget {
  const BlueHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.bottom,
    this.onBack,
    this.titleSize = 26,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? bottom;
  final VoidCallback? onBack;
  final double titleSize;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(onBack == null ? 20 : 8, top + 16, 16, 20),
        decoration: const BoxDecoration(
          gradient: Tr.headerGradient,
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (onBack != null)
                  IconButton(
                    tooltip: 'ย้อนกลับ',
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: onBack == null ? 0 : 6),
                    child: Text(
                      title,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: titleSize,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            if (subtitle != null)
              Padding(
                padding: EdgeInsets.only(top: 4, left: onBack == null ? 0 : 12),
                child: Text(
                  subtitle!,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
            if (bottom != null)
              Padding(
                padding: EdgeInsets.only(top: 14, left: onBack == null ? 0 : 12),
                child: bottom!,
              ),
          ],
        ),
      ),
    );
  }
}

/// Rounded square tile holding an icon or an illustration.
class IconTile extends StatelessWidget {
  const IconTile({super.key, this.icon, this.asset, this.size = 52});

  final IconData? icon;
  final String? asset;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Tr.primaryLight,
      borderRadius: BorderRadius.circular(14),
    ),
    clipBehavior: Clip.antiAlias,
    child: asset != null
        ? Image.asset(
            asset!,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                Icon(icon ?? Icons.image_outlined, color: Tr.primary),
          )
        : Icon(icon, color: Tr.primary, size: size * .5),
  );
}

/// Status pill such as "น่าจะมีสิทธิ์" or "ต้องตรวจต่อ".
class Pill extends StatelessWidget {
  const Pill(
    this.text, {
    super.key,
    this.fg = Tr.primary,
    this.bg = Tr.primaryLight,
    this.icon,
  });

  const Pill.ok(this.text, {super.key})
    : fg = Tr.ok,
      bg = Tr.okBg,
      icon = Icons.check_circle_outline;

  const Pill.warn(this.text, {super.key})
    : fg = Tr.warn,
      bg = Tr.warnBg,
      icon = Icons.error_outline;

  const Pill.muted(this.text, {super.key})
    : fg = Tr.muted,
      bg = const Color(0xFFF1F5F9),
      icon = Icons.remove_circle_outline;

  final String text;
  final Color fg;
  final Color bg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              color: fg,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .24),
    child: Image.asset(
      Tr.logo,
      width: size,
      height: size,
      errorBuilder: (_, _, _) => Icon(Icons.map, size: size, color: Tr.primary),
    ),
  );
}

/// Section heading with an optional trailing label (".sec").
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: const TextStyle(
              color: Tr.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    ),
  );
}

/// Icon + label + value row used in detail cards (".row").
class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Tr.primary),
        const SizedBox(width: 10),
        SizedBox(
          width: 96,
          child: Text(label, style: const TextStyle(color: Tr.muted)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
