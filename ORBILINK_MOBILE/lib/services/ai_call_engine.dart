/// Motor local de assistência às chamadas ORBILINK.
/// Esta primeira versão aplica regras adaptativas; não afirma executar um
/// modelo neural de melhoria audiovisual. O processamento nativo de áudio
/// é solicitado ao WebRTC (AEC, NS e AGC) e a qualidade é ajustada por métricas.
class AiCallEngine {
  const AiCallEngine();

  Map<String, dynamic> get mediaConstraints => {
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': {
          'facingMode': 'user',
          'width': {'ideal': 1280, 'max': 1280},
          'height': {'ideal': 720, 'max': 720},
          'frameRate': {'ideal': 24, 'max': 30},
        },
      };

  /// Devolve um perfil recomendado com base nas métricas WebRTC disponíveis.
  /// Valores ausentes não são tratados como uma medição perfeita.
  CallQualityProfile recommend({
    required double? packetLossPercent,
    required double? jitterMs,
    required double? roundTripMs,
  }) {
    final loss = packetLossPercent ?? 3.0;
    final jitter = jitterMs ?? 35.0;
    final rtt = roundTripMs ?? 250.0;
    final score = (100 - loss * 8 - (jitter > 20 ? (jitter - 20) * .6 : 0) -
            (rtt > 120 ? (rtt - 120) * .08 : 0))
        .clamp(0, 100)
        .toDouble();
    if (score >= 80) return CallQualityProfile('alta', 1200000, 720, score);
    if (score >= 55) return CallQualityProfile('equilibrada', 650000, 480, score);
    return CallQualityProfile('economia de dados', 250000, 360, score);
  }
}

class CallQualityProfile {
  final String label;
  final int maxBitrate;
  final int height;
  final double score;
  const CallQualityProfile(this.label, this.maxBitrate, this.height, this.score);
}
