import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Thai is the default listening language. The device recognizer (Android
/// RecognitionService, usually Google) does the transcription; the app never
/// records or uploads audio itself.
const thaiLocaleId = 'th_TH';

/// What the mic button needs from a recognizer. Tests pass a fake.
abstract class SpeechInput {
  /// Asks for the microphone permission the first time. False when the device
  /// has no recognizer or the person refused.
  Future<bool> initialize({
    required void Function(String error, bool permanent) onError,
    required void Function(bool listening) onListening,
  });

  /// The locale to listen in: Thai when the device lists it, otherwise Thai
  /// anyway (many recognizers accept it without listing it).
  Future<String> thaiLocale();

  Future<void> listen({
    required String localeId,
    required void Function(String words, bool isFinal) onResult,
  });

  Future<void> stop();
}

class DeviceSpeechInput implements SpeechInput {
  DeviceSpeechInput([SpeechToText? engine]) : _engine = engine ?? SpeechToText();
  final SpeechToText _engine;

  @override
  Future<bool> initialize({
    required void Function(String error, bool permanent) onError,
    required void Function(bool listening) onListening,
  }) async {
    try {
      return await _engine.initialize(
        onError: (SpeechRecognitionError e) => onError(e.errorMsg, e.permanent),
        onStatus: (status) =>
            onListening(status == SpeechToText.listeningStatus),
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String> thaiLocale() async {
    try {
      final locales = await _engine.locales();
      for (final l in locales) {
        final id = l.localeId.replaceAll('-', '_').toLowerCase();
        if (id == 'th_th' || id == 'th') return l.localeId;
      }
    } catch (_) {}
    return thaiLocaleId;
  }

  @override
  Future<void> listen({
    required String localeId,
    required void Function(String words, bool isFinal) onResult,
  }) {
    return _engine.listen(
      onResult: (SpeechRecognitionResult r) =>
          onResult(r.recognizedWords, r.finalResult),
      listenOptions: SpeechListenOptions(
        localeId: localeId,
        partialResults: true,
        listenMode: ListenMode.dictation,
        cancelOnError: true,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Future<void> stop() => _engine.stop();
}

/// Thai messages for recognizer errors. Every one leaves the typed text in place.
String speechErrorText(String error) => switch (error) {
  'error_permission' ||
  'error_insufficient_permissions' =>
    'α╕óα╕▒α╕çα╣äα╕íα╣êα╣äα╕öα╣ëα╕¡α╕Öα╕╕α╕ìα╕▓α╕òα╣äα╕íα╕äα╣î α╕₧α╕┤α╕íα╕₧α╣îα╣üα╕ùα╕Öα╣äα╕öα╣ë α╕½α╕úα╕╖α╕¡α╣Çα╕¢α╕┤α╕öα╕¬α╕┤α╕ùα╕ÿα╕┤α╣îα╣äα╕íα╕äα╣îα╣âα╕Öα╕òα╕▒α╣ëα╕çα╕äα╣êα╕▓α╣Çα╕äα╕úα╕╖α╣êα╕¡α╕ç',
  'error_no_match' ||
  'error_speech_timeout' => 'α╣äα╕íα╣êα╣äα╕öα╣ëα╕óα╕┤α╕Öα╣Çα╕¬α╕╡α╕óα╕çα╕èα╕▒α╕öα╣Çα╕êα╕Ö α╕Ñα╕¡α╕çα╕üα╕öα╣äα╕íα╕äα╣îα╕¡α╕╡α╕üα╕äα╕úα╕▒α╣ëα╕çα╕½α╕úα╕╖α╕¡α╕₧α╕┤α╕íα╕₧α╣îα╣üα╕ùα╕Ö',
  'error_network' ||
  'error_network_timeout' ||
  'error_server' ||
  'error_server_disconnected' =>
    'α╕ûα╕¡α╕öα╣Çα╕¬α╕╡α╕óα╕çα╣äα╕íα╣êα╣äα╕öα╣ëα╣Çα╕₧α╕úα╕▓α╕░α╣Çα╕Öα╣çα╕òα╕éα╕▒α╕öα╕éα╣ëα╕¡α╕ç α╕₧α╕┤α╕íα╕₧α╣îα╣üα╕ùα╕Öα╣äα╕öα╣ëα╣Çα╕Ñα╕ó',
  'error_language_not_supported' ||
  'error_language_unavailable' =>
    'α╣Çα╕äα╕úα╕╖α╣êα╕¡α╕çα╕Öα╕╡α╣ëα╕óα╕▒α╕çα╣äα╕íα╣êα╕úα╕¡α╕çα╕úα╕▒α╕Üα╕üα╕▓α╕úα╕ûα╕¡α╕öα╣Çα╕¬α╕╡α╕óα╕çα╕áα╕▓α╕⌐α╕▓α╣äα╕ùα╕ó α╕₧α╕┤α╕íα╕₧α╣îα╣üα╕ùα╕Öα╣äα╕öα╣ëα╣Çα╕Ñα╕ó',
  'error_busy' => 'α╣äα╕íα╕äα╣îα╕üα╕│α╕Ñα╕▒α╕çα╕ûα╕╣α╕üα╣âα╕èα╣ëα╕¡α╕óα╕╣α╣ê α╕Ñα╕¡α╕çα╣âα╕½α╕íα╣êα╕¡α╕╡α╕üα╕äα╕úα╕▒α╣ëα╕ç',
  _ => 'α╕ûα╕¡α╕öα╣Çα╕¬α╕╡α╕óα╕çα╣äα╕íα╣êα╕¬α╕│α╣Çα╕úα╣çα╕ê α╕₧α╕┤α╕íα╕₧α╣îα╣üα╕ùα╕Öα╣äα╕öα╣ëα╣Çα╕Ñα╕ó',
};

/// Mic button for the chat composer. It writes what it hears into [controller]
/// so the person can correct it, then they press send themselves.
class MicButton extends StatefulWidget {
  const MicButton({
    super.key,
    required this.controller,
    required this.speech,
    this.enabled = true,
    this.onMessage,
  });

  final TextEditingController controller;
  final SpeechInput speech;
  final bool enabled;

  /// Short status for the person, for example when the device has no recognizer.
  final void Function(String message)? onMessage;

  @override
  State<MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<MicButton> {
  bool _explained = false;
  bool? _ready;
  bool _listening = false;
  String _before = '';

  void _say(String text) {
    if (widget.onMessage != null) {
      widget.onMessage!(text);
    } else if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<bool> _explain() async {
    if (_explained) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('α╕₧α╕╣α╕öα╣üα╕ùα╕Öα╕₧α╕┤α╕íα╕₧α╣î'),
        content: const Text(
          'α╕üα╕öα╣äα╕íα╕äα╣îα╣üα╕Ñα╣ëα╕ºα╕₧α╕╣α╕öα╣Çα╕¢α╣çα╕Öα╕áα╕▓α╕⌐α╕▓α╣äα╕ùα╕ó α╕úα╕░α╕Üα╕Üα╕ûα╕¡α╕öα╣Çα╕¬α╕╡α╕óα╕çα╕éα╕¡α╕çα╣Çα╕äα╕úα╕╖α╣êα╕¡α╕çα╕êα╕░α╣Çα╕¢α╕Ñα╕╡α╣êα╕óα╕Öα╣Çα╕¢α╣çα╕Öα╕éα╣ëα╕¡α╕äα╕ºα╕▓α╕íα╣âα╕Öα╕èα╣êα╕¡α╕çα╕₧α╕┤α╕íα╕₧α╣î '
          'α╕äα╕╕α╕ôα╣üα╕üα╣ëα╕éα╣ëα╕¡α╕äα╕ºα╕▓α╕íα╣äα╕öα╣ëα╕üα╣êα╕¡α╕Öα╕üα╕öα╕¬α╣êα╕ç α╣üα╕¡α╕¢α╣äα╕íα╣êα╣äα╕öα╣ëα╕Üα╕▒α╕Öα╕ùα╕╢α╕üα╣Çα╕¬α╕╡α╕óα╕ç\n\n'
          'α╕¡α╕óα╣êα╕▓α╕₧α╕╣α╕öα╣Çα╕Ñα╕éα╕Üα╕▒α╕òα╕ú α╣Çα╕Ñα╕éα╕Üα╕▒α╕ìα╕èα╕╡ α╕úα╕½α╕▒α╕¬α╕£α╣êα╕▓α╕Ö α╕½α╕úα╕╖α╕¡ OTP',
        ),
        actions: [
          TextButton(
            key: const Key('mic-back-to-typing'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('α╕üα╕Ñα╕▒α╕Üα╣äα╕¢α╕₧α╕┤α╕íα╕₧α╣î'),
          ),
          FilledButton(
            key: const Key('mic-start'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('α╣Çα╕úα╕┤α╣êα╕íα╕₧α╕╣α╕ö'),
          ),
        ],
      ),
    );
    if (go == true) _explained = true;
    return go == true;
  }

  Future<void> _toggle() async {
    if (_listening) {
      await widget.speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    if (!await _explain()) return;
    _ready ??= await widget.speech.initialize(
      onError: (error, permanent) {
        if (!mounted) return;
        setState(() => _listening = false);
        _say(speechErrorText(error));
      },
      onListening: (listening) {
        if (mounted) setState(() => _listening = listening);
      },
    );
    if (_ready != true) {
      _ready = null; // allow a retry after the person grants the permission
      _say('α╣Çα╕äα╕úα╕╖α╣êα╕¡α╕çα╕Öα╕╡α╣ëα╕óα╕▒α╕çα╣âα╕èα╣ëα╕üα╕▓α╕úα╕ûα╕¡α╕öα╣Çα╕¬α╕╡α╕óα╕çα╣äα╕íα╣êα╣äα╕öα╣ë α╕½α╕úα╕╖α╕¡α╕óα╕▒α╕çα╣äα╕íα╣êα╣äα╕öα╣ëα╕¡α╕Öα╕╕α╕ìα╕▓α╕òα╣äα╕íα╕äα╣î α╕₧α╕┤α╕íα╕₧α╣îα╣üα╕ùα╕Öα╣äα╕öα╣ëα╣Çα╕Ñα╕ó');
      return;
    }
    final locale = await widget.speech.thaiLocale();
    _before = widget.controller.text.trimRight();
    if (!mounted) return;
    setState(() => _listening = true);
    await widget.speech.listen(
      localeId: locale,
      onResult: (words, isFinal) {
        if (!mounted) return;
        final text = _before.isEmpty ? words : '$_before $words';
        widget.controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
        if (isFinal) setState(() => _listening = false);
      },
    );
  }

  @override
  void dispose() {
    if (_listening) widget.speech.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      key: const Key('chat-mic'),
      tooltip: _listening ? 'α╕½α╕óα╕╕α╕öα╕ƒα╕▒α╕ç' : 'α╕₧α╕╣α╕öα╣üα╕ùα╕Öα╕₧α╕┤α╕íα╕₧α╣î (α╕áα╕▓α╕⌐α╕▓α╣äα╕ùα╕ó)',
      isSelected: _listening,
      icon: const Icon(Icons.mic_none),
      selectedIcon: Icon(Icons.mic, color: scheme.error),
      onPressed: widget.enabled ? _toggle : null,
    );
  }
}
