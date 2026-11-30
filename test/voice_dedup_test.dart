import 'package:flutter_test/flutter_test.dart';
import 'package:wallet_ai/data/datasources/voice_service.dart';

void main() {
  group('VoiceService.mergeTranscriptChunk (anti-duplicación Android)', () {
    test('descarta duplicado exacto emitido dos veces por finalResult', () {
      expect(
        VoiceService.mergeTranscriptChunk(
          'gasté 20 soles en almuerzo',
          'gasté 20 soles en almuerzo',
        ),
        'gasté 20 soles en almuerzo',
      );
    });

    test('descarta duplicado aunque varíen mayúsculas o puntuación', () {
      expect(
        VoiceService.mergeTranscriptChunk(
          'Gasté 20 soles en almuerzo.',
          'gasté 20 soles en almuerzo',
        ),
        'Gasté 20 soles en almuerzo.',
      );
    });

    test('reemplaza en vez de duplicar cuando Android envía buffer acumulado + nuevas palabras', () {
      expect(
        VoiceService.mergeTranscriptChunk(
          'gasté 20 soles',
          'gasté 20 soles en almuerzo hoy',
        ),
        'gasté 20 soles en almuerzo hoy',
      );
    });

    test('fusiona sin repetir palabras solapadas entre tramos', () {
      expect(
        VoiceService.mergeTranscriptChunk(
          'compré pan y leche',
          'y leche por 15 soles',
        ),
        'compré pan y leche por 15 soles',
      );
    });

    test('concatena normalmente cuando son frases distintas', () {
      expect(
        VoiceService.mergeTranscriptChunk(
          'gasté 20 soles en almuerzo',
          'con tarjeta BCP',
        ),
        'gasté 20 soles en almuerzo con tarjeta BCP',
      );
    });
  });
}
