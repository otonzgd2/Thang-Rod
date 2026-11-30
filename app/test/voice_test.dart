import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_anywhere/main.dart';
import 'package:money_anywhere/voice.dart';

import 'fixtures.dart';
import 'helpers.dart';

/// Scripted recognizer: records calls and replays the words it is given.
class FakeSpeech implements SpeechInput {
  FakeSpeech({this.available = true, this.words = const [], this.error});
  final bool available;
  final List<(String, bool)> words;
  final String? error;
  int initCalls = 0;
  final listenLocales = <String>[];
  int stops = 0;
  void Function(String, bool)? _onError;

  @override
  Future<bool> initialize({
    required void Function(String error, bool permanent) onError,
    required void Function(bool listening) onListening,
  }) async {
    initCalls++;
    _onError = onError;
    return available;
  }

  @override
  Future<String> thaiLocale() async => thaiLocaleId;

  @override
  Future<void> listen({
    required String localeId,
    required void Function(String words, bool isFinal) onResult,
  }) async {
    listenLocales.add(localeId);
    if (error != null) {
      _onError?.call(error!, true);
      return;
    }
    for (final (w, isFinal) in words) {
      onResult(w, isFinal);
    }
  }

  @override
  Future<void> stop() async => stops++;
}

Future<TextEditingController> pumpMic(WidgetTester tester, FakeSpeech speech, {String text = ''}) async {
  final controller = TextEditingController(text: text);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Row(
          children: [
            Expanded(child: TextField(key: const Key('input'), controller: controller)),
            MicButton(controller: controller, speech: speech),
          ],
        ),
      ),
    ),
  );
  return controller;
}

void main() {
  testWidgets('explains first; back to typing does not start the recognizer', (tester) async {
    final speech = FakeSpeech();
    final controller = await pumpMic(tester, speech, text: 'α╕₧α╕┤α╕íα╕₧α╣îα╣äα╕ºα╣ëα╕üα╣êα╕¡α╕Ö');
    await tester.tap(find.byKey(const Key('chat-mic')));
    await tester.pumpAndSettle();
    expect(find.text('α╕₧α╕╣α╕öα╣üα╕ùα╕Öα╕₧α╕┤α╕íα╕₧α╣î'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mic-back-to-typing')));
    await tester.pumpAndSettle();
    expect(speech.initCalls, 0);
    expect(controller.text, 'α╕₧α╕┤α╕íα╕₧α╣îα╣äα╕ºα╣ëα╕üα╣êα╕¡α╕Ö');
  });

  testWidgets('listens in Thai and writes words into the box for editing, without sending', (tester) async {
    final speech = FakeSpeech(words: const [('α╕Öα╣ëα╕│α╕ùα╣êα╕ºα╕í', false), ('α╕Öα╣ëα╕│α╕ùα╣êα╕ºα╕íα╕úα╣ëα╕▓α╕Öα╕äα╣êα╕░', true)]);
    final controller = await pumpMic(tester, speech, text: 'α╕¬α╕ºα╕▒α╕¬α╕öα╕╡α╕äα╣êα╕░');
    await tester.tap(find.byKey(const Key('chat-mic')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mic-start')));
    await tester.pumpAndSettle();
    expect(speech.listenLocales, [thaiLocaleId]);
    expect(controller.text, 'α╕¬α╕ºα╕▒α╕¬α╕öα╕╡α╕äα╣êα╕░ α╕Öα╣ëα╕│α╕ùα╣êα╕ºα╕íα╕úα╣ëα╕▓α╕Öα╕äα╣êα╕░', reason: 'appends to what was typed');
    await tester.enterText(find.byKey(const Key('input')), 'α╕¬α╕ºα╕▒α╕¬α╕öα╕╡α╕äα╣êα╕░ α╕Öα╣ëα╕│α╕ùα╣êα╕ºα╕íα╕úα╣ëα╕▓α╕Öα╕éα╣ëα╕▓α╕ºα╣üα╕üα╕çα╕äα╣êα╕░');
    expect(controller.text, 'α╕¬α╕ºα╕▒α╕¬α╕öα╕╡α╕äα╣êα╕░ α╕Öα╣ëα╕│α╕ùα╣êα╕ºα╕íα╕úα╣ëα╕▓α╕Öα╕éα╣ëα╕▓α╕ºα╣üα╕üα╕çα╕äα╣êα╕░', reason: 'the person can correct it');

    // The explanation is shown once per screen.
    await tester.tap(find.byKey(const Key('chat-mic')));
    await tester.pumpAndSettle();
    expect(find.text('α╕₧α╕╣α╕öα╣üα╕ùα╕Öα╕₧α╕┤α╕íα╕₧α╣î'), findsNothing);
    expect(speech.listenLocales.length, 2);
  });

  testWidgets('no recognizer or refused permission falls back to typing', (tester) async {
    final speech = FakeSpeech(available: false);
    final controller = await pumpMic(tester, speech, text: 'α╕éα╣ëα╕¡α╕äα╕ºα╕▓α╕íα╣Çα╕öα╕┤α╕í');
    await tester.tap(find.byKey(const Key('chat-mic')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mic-start')));
    await tester.pumpAndSettle();
    expect(find.textContaining('α╕₧α╕┤α╕íα╕₧α╣îα╣üα╕ùα╕Öα╣äα╕öα╣ëα╣Çα╕Ñα╕ó'), findsOneWidget);
    expect(speech.listenLocales, isEmpty);
    expect(controller.text, 'α╕éα╣ëα╕¡α╕äα╕ºα╕▓α╕íα╣Çα╕öα╕┤α╕í');

    // A later tap asks the recognizer again (the person may have granted the permission).
    await tester.tap(find.byKey(const Key('chat-mic')));
    await tester.pumpAndSettle();
    expect(speech.initCalls, 2);
  });

  testWidgets('recognizer error shows a Thai message and keeps the text', (tester) async {
    final speech = FakeSpeech(error: 'error_no_match');
    final controller = await pumpMic(tester, speech, text: 'α╕éα╣ëα╕¡α╕äα╕ºα╕▓α╕íα╣Çα╕öα╕┤α╕í');
    await tester.tap(find.byKey(const Key('chat-mic')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mic-start')));
    await tester.pumpAndSettle();
    expect(find.text(speechErrorText('error_no_match')), findsOneWidget);
    expect(controller.text, 'α╕éα╣ëα╕¡α╕äα╕ºα╕▓α╕íα╣Çα╕öα╕┤α╕í');
  });

  test('Thai error messages cover permission, network and language', () {
    expect(speechErrorText('error_permission'), contains('α╕¡α╕Öα╕╕α╕ìα╕▓α╕òα╣äα╕íα╕äα╣î'));
    expect(speechErrorText('error_network'), contains('α╣Çα╕Öα╣çα╕ò'));
    expect(speechErrorText('error_language_not_supported'), contains('α╕áα╕▓α╕⌐α╕▓α╣äα╕ùα╕ó'));
    expect(speechErrorText('something_new'), contains('α╕₧α╕┤α╕íα╕₧α╣îα╣üα╕ùα╕Ö'));
  });

  testWidgets('chat tab shows the mic next to send', (tester) async {
    bigScreen(tester);
    await tester.pumpWidget(StarterApp(openApi: () async => FakeApi(shellRoutes()), openUrl: (_) async => true));
    await tester.pumpAndSettle();
    await tapTab(tester, 'α╕äα╕╕α╕óα╕üα╕▒α╕Ü AI');
    expect(find.byKey(const Key('chat-mic')), findsOneWidget);
    expect(find.byTooltip('α╕₧α╕╣α╕öα╣üα╕ùα╕Öα╕₧α╕┤α╕íα╕₧α╣î (α╕áα╕▓α╕⌐α╕▓α╣äα╕ùα╕ó)'), findsOneWidget);
    expect(find.byTooltip('α╕¬α╣êα╕ç'), findsOneWidget);
  });
}
