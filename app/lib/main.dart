import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'chat.dart';
import 'common.dart';
import 'onboarding.dart';
import 'screens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(StarterApp(openApi: Api.open));
}

class StarterApp extends StatelessWidget {
  const StarterApp({super.key, required this.openApi, this.openUrl});

  final Future<Api> Function() openApi;
  final UrlOpener? openUrl;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: largeText,
    builder: (context, large, _) => MaterialApp(
      title: 'ทางรอด',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // Large text (account tab): scale every screen, on top of the phone setting.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: large
                ? TextScaler.linear(media.textScaler.scale(1) * 1.3)
                : media.textScaler,
          ),
          child: child!,
        );
      },
      home: AppRoot(openApi: openApi, openUrl: openUrl ?? openExternalUrl),
    ),
  );
}

enum _Stage { checking, offline, startup, ready }

/// Consent → mock persona (with or without mock ThaID) → five tabs.
class AppRoot extends StatefulWidget {
  const AppRoot({super.key, required this.openApi, required this.openUrl});

  final Future<Api> Function() openApi;
  final UrlOpener openUrl;

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  Api? _api;
  _Stage _stage = _Stage.checking;
  Object? _error;
  int _session = 0;
  StartupResult? _startup;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _api?.close();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _stage = _Stage.checking;
      _error = null;
    });
    try {
      final api = _api ?? await widget.openApi();
      if (!mounted) {
        api.close();
        return;
      }
      _api = api;
      final consents = await api.get('/v1/me/consents');
      final current = asMap(consents['current']);
      final ok =
          current.isNotEmpty &&
          consents['needsRenewal'] != true &&
          asMap(current['purposes'])['core'] == true;
      setState(() => _stage = ok ? _Stage.ready : _Stage.startup);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _stage = _Stage.offline;
        });
      }
    }
  }

  void _restart({bool fromConsent = false}) => setState(() {
    _session++;
    _startup = null;
    _stage = _Stage.startup;
  });

  @override
  Widget build(BuildContext context) {
    final api = _api;
    switch (_stage) {
      case _Stage.checking:
        return const _Splash();
      case _Stage.offline:
        return _Splash(
          child: Column(
            children: [
              const Text(
                'เชื่อมต่อ API ไม่ได้',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              if (_error != null) ErrorPanel(_error!),
              Text(
                api?.baseUrl.origin ?? apiBaseUrl,
                style: const TextStyle(color: Tr.muted),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _start,
                child: const Text('ตรวจการเชื่อมต่อ'),
              ),
            ],
          ),
        );
      case _Stage.startup:
        return StartupFlow(
          key: ValueKey('startup-$_session'),
          api: api!,
          onDone: (result) => setState(() {
            _session++;
            _startup = result;
            _stage = _Stage.ready;
          }),
        );
      case _Stage.ready:
        return AppShell(
          key: ValueKey('shell-$_session'),
          api: api!,
          openUrl: widget.openUrl,
          restart: _restart,
          startup: _startup,
        );
    }
  }
}

/// Logo in the middle of the page while loading (reference task1-01).
class _Splash extends StatelessWidget {
  const _Splash({this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppLogo(size: 112),
              const SizedBox(height: 16),
              const Text(
                'ทางรอด',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: Tr.primaryDark,
                ),
              ),
              const Text(
                'หาเงินที่ควรได้ และงานใกล้บ้าน',
                style: TextStyle(color: Tr.muted),
              ),
              const SizedBox(height: 28),
              child ??
                  const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
            ],
          ),
        ),
      ),
    ),
  );
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.api,
    required this.openUrl,
    required this.restart,
    this.startup,
  });

  final Api api;
  final UrlOpener openUrl;
  final void Function({bool fromConsent}) restart;

  /// Set right after onboarding: open โอกาส and say what was found
  /// (reference finishMockStartup).
  final StartupResult? startup;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late AppTab _tab = widget.startup == null ? AppTab.home : AppTab.opportunities;
  final Map<AppTab, int> _visits = {for (final t in AppTab.values) t: 0};
  late final Set<AppTab> _opened = {AppTab.home, _tab};
  final _chatDraft = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    final s = widget.startup;
    if (s == null || s.found == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.found! > 0
                ? 'ประเมินแล้ว เจอ ${s.found} รายการที่ควรตรวจต่อ'
                : 'ประเมินแล้ว ยังไม่เจอรายการที่ควรตรวจต่อ',
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _chatDraft.dispose();
    super.dispose();
  }

  void _goTo(AppTab tab) => setState(() {
    _tab = tab;
    _opened.add(tab);
    // Home and plans re-read the API on every visit to show confirmed data.
    if (tab == AppTab.home || tab == AppTab.plans) {
      _visits[tab] = _visits[tab]! + 1;
    }
  });

  Widget _page(AppTab tab) {
    if (!_opened.contains(tab)) return const SizedBox.shrink();
    final key = ValueKey('${tab.name}-${_visits[tab]}');
    return switch (tab) {
      AppTab.home => HomeScreen(key: key),
      AppTab.chat => const ChatScreen(),
      AppTab.opportunities => const OpportunitiesScreen(),
      AppTab.plans => PlansScreen(key: key),
      AppTab.account => AccountScreen(key: key),
    };
  }

  @override
  Widget build(BuildContext context) => AppScope(
    api: widget.api,
    openUrl: widget.openUrl,
    goTo: _goTo,
    restart: widget.restart,
    chatDraft: _chatDraft,
    child: Scaffold(
      body: IndexedStack(
        index: _tab.index,
        children: [for (final t in AppTab.values) _page(t)],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Tr.line)),
        ),
        child: NavigationBar(
          selectedIndex: _tab.index,
          onDestinationSelected: (value) => _goTo(AppTab.values[value]),
          destinations: [
            for (final tab in AppTab.values)
              NavigationDestination(
                icon: Icon(tab.icon),
                selectedIcon: Icon(tab.selectedIcon),
                label: tab.label,
              ),
          ],
        ),
      ),
    ),
  );
}
