import 'package:speech_to_text/speech_to_text.dart';
import 'package:logger/logger.dart';

class VoiceService {
  final SpeechToText _speech = SpeechToText();
  final _logger = Logger();
  bool _isAvailable = false;
  String? _cachedLocaleId;
  Future<bool>? _initFuture;
  void Function(String)? _statusListener;
  void Function(String)? _errorListener;

  static String _normalizeForCompare(String input) => input
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Combina el texto ya confirmado ([committed]) con un nuevo fragmento ([liveChunk])
  /// evitando duplicaciones típicas del `SpeechRecognizer` de Android (reemisión de
  /// `finalResult`, buffer acumulado repetido o solapamiento de palabras finales).
  static String mergeTranscriptChunk(String committed, String liveChunk) {
    final base = committed.trim();
    final incoming = liveChunk.trim();
    if (incoming.isEmpty) return base;
    if (base.isEmpty) return incoming;

    final baseNorm = _normalizeForCompare(base);
    final incNorm = _normalizeForCompare(incoming);
    if (incNorm.isEmpty) return base;
    if (baseNorm.isEmpty) return incoming;

    // Duplicado exacto o el texto confirmado ya termina con el fragmento entrante
    if (incNorm == baseNorm || baseNorm.endsWith(incNorm)) {
      return base;
    }

    // Android reenvió el texto previo completo más palabras nuevas
    if (incNorm.startsWith(baseNorm)) {
      return incoming;
    }

    // Solapamiento parcial de palabras (sufijo de base == prefijo de incoming)
    final baseWords = base.split(RegExp(r'\s+'));
    final incWords = incoming.split(RegExp(r'\s+'));
    final baseNormWords = baseWords.map(_normalizeForCompare).toList();
    final incNormWords = incWords.map(_normalizeForCompare).toList();
    final maxOverlap =
        baseNormWords.length < incNormWords.length
            ? baseNormWords.length
            : incNormWords.length;

    for (var overlap = maxOverlap; overlap >= 1; overlap--) {
      var matches = true;
      for (var i = 0; i < overlap; i++) {
        if (baseNormWords[baseNormWords.length - overlap + i] !=
            incNormWords[i]) {
          matches = false;
          break;
        }
      }
      if (matches) {
        final tail = incWords.sublist(overlap);
        return tail.isEmpty ? base : '$base ${tail.join(' ')}';
      }
    }

    return '$base $incoming';
  }

  Future<bool> initialize() {
    if (_isAvailable) return Future.value(true);
    return _initFuture ??= _speech
        .initialize(
          onError: (val) {
            _logger.e('onError: $val');
            _errorListener?.call(val.errorMsg);
          },
          onStatus: (val) {
            _logger.i('onStatus: $val');
            _statusListener?.call(val);
          },
        )
        .then((ok) async {
          _isAvailable = ok;
          if (ok && _cachedLocaleId == null) {
            _cachedLocaleId = await _resolveSpanishLocaleId();
          }
          return ok;
        })
        .catchError((_) {
          _initFuture = null;
          return false;
        });
  }

  Future<String?> _resolveSpanishLocaleId() async {
    try {
      final locales = await _speech.locales();
      if (locales.isEmpty) return 'es_PE';
      for (final preferred in ['es_PE', 'es_419', 'es_ES', 'es_MX']) {
        final match = locales
            .where((l) => l.localeId.toLowerCase() == preferred.toLowerCase())
            .firstOrNull;
        if (match != null) return match.localeId;
      }
      final anySpanish = locales
          .where((l) => l.localeId.toLowerCase().startsWith('es'))
          .firstOrNull;
      return anySpanish?.localeId;
    } catch (_) {
      return 'es_PE';
    }
  }

  Future<void> listen({
    required void Function(String text, bool isFinal) onResult,
    required void Function(String status) onStatus,
    void Function(String error)? onError,
    bool onDevice = false,
  }) async {
    _statusListener = onStatus;
    _errorListener = onError;

    if (!_isAvailable) {
      final available = await initialize();
      if (!available) {
        onStatus('unavailable');
        return;
      }
    }

    final localeId = _cachedLocaleId ??= await _resolveSpanishLocaleId();

    // Cancelar cualquier sesión residual antes de iniciar una nueva para evitar
    // callbacks cruzados o resultados finales duplicados.
    if (_speech.isListening) {
      await _speech.cancel();
    }

    await _speech.listen(
      onResult: (result) {
        onResult(result.recognizedWords, result.finalResult);
      },
      localeId: onDevice ? null : localeId,
      listenFor: const Duration(seconds: 60),
      pauseFor: const Duration(seconds: 5),
      listenOptions: SpeechListenOptions(
        cancelOnError: false,
        partialResults: true,
        onDevice: onDevice,
        listenMode: ListenMode.dictation,
      ),
    );
  }

  Future<void> stop() async {
    _statusListener = null;
    _errorListener = null;
    await _speech.stop();
  }

  Future<void> cancel() async {
    _statusListener = null;
    _errorListener = null;
    await _speech.cancel();
  }
}
