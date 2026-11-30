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
  Widget build(BuildContext context) => MaterialApp(
    title: 'ทางรอด',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B4FD6)),
      scaffoldBackgroundColor: const Color(0xFFF4F7FC),
    ),
    home: AppRoot(openApi: openApi, openUrl: openUrl ?? openExternalUrl),
  );
}

enum _Stage { checking, offline, consent, persona, ready }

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
      setState(() => _stage = ok ? _Stage.ready : _Stage.consent);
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
    _stage = fromConsent ? _Stage.consent : _Stage.persona;
  });

  @override
  Widget build(BuildContext context) {
    final api = _api;
    switch (_stage) {
      case _Stage.checking:
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      case _Stage.offline:
        return Scaffold(
          appBar: AppBar(title: const Text('ทางรอด')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text('เชื่อมต่อ API ไม่ได้'),
              if (_error != null) ErrorPanel(_error!),
              Text(api?.baseUrl.origin ?? apiBaseUrl),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _start,
                child: const Text('ตรวจการเชื่อมต่อ'),
              ),
            ],
          ),
        );
      case _Stage.consent:
        return ConsentScreen(
          key: ValueKey('consent-$_session'),
          api: api!,
          onDone: () => setState(() => _stage = _Stage.persona),
        );
      case _Stage.persona:
        return PersonaScreen(
          key: ValueKey('persona-$_session'),
          api: api!,
          onDone: () => setState(() {
            _session++;
            _stage = _Stage.ready;
          }),
        );
      case _Stage.ready:
        return AppShell(
          key: ValueKey('shell-$_session'),
          api: api!,
          openUrl: widget.openUrl,
          restart: _restart,
        );
    }
  }
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.api,
    required this.openUrl,
    required this.restart,
  });

  final Api api;
  final UrlOpener openUrl;
  final void Function({bool fromConsent}) restart;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppTab _tab = AppTab.home;
  final Map<AppTab, int> _visits = {for (final t in AppTab.values) t: 0};
  final Set<AppTab> _opened = {AppTab.home};

  void _goTo(AppTab tab) => setState(() {
    _tab = tab;
    _opened.add(tab);
    // Home and plans re-read the API on every visit to show confirmed data.
    if (tab == AppTab.home || tab == AppTab.plans) _visits[tab] = _visits[tab]! + 1;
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
    child: Scaffold(
      appBar: AppBar(title: Text('ทางรอด · ${_tab.label}')),
      body: SafeArea(
        child: IndexedStack(
          index: _tab.index,
          children: [for (final t in AppTab.values) _page(t)],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab.index,
        onDestinationSelected: (value) => _goTo(AppTab.values[value]),
        destinations: [
          for (final tab in AppTab.values)
            NavigationDestination(icon: Icon(tab.icon), label: tab.label),
        ],
      ),
    ),
  );
}
