import 'dart:async';
import 'package:flutter/services.dart';

/// Ponte Flutter para o motor nativo de reconstrução espacial ORBILINK.
/// O módulo Android (ARCore/MediaPipe ou equivalente) deve implementar estes
/// canais. Sem esse módulo, o motor declara-se indisponível e não inventa
/// modelos/avatares para representar a pessoa.
class SpatialReconstructionEngine {
  static const MethodChannel _methods =
      MethodChannel('orbilink/spatial_capture');
  static const EventChannel _events =
      EventChannel('orbilink/spatial_frames');

  StreamSubscription<dynamic>? _subscription;
  final StreamController<SpatialFrame> _frames =
      StreamController<SpatialFrame>.broadcast();
  final StreamController<String> _status = StreamController<String>.broadcast();
  String? lastError;
  bool _initialized = false;
  bool _capturing = false;
  bool _volumetric = false;

  Stream<SpatialFrame> get frames => _frames.stream;
  Stream<String> get status => _status.stream;
  bool get isCapturing => _capturing || _volumetric;
  bool get isVolumetric => _volumetric;

  /// Verifica se o módulo nativo de captura espacial está instalado.
  /// Retorna false em instalações Flutter sem o bridge Android.
  Future<bool> initialize() async {
    if (_initialized) return true;
    try {
      final result = await _methods.invokeMethod<bool>('isAvailable');
      _initialized = result == true;
      if (_initialized) {
        _subscription = _events.receiveBroadcastStream().listen(
          (event) {
            if (event is Map && event['kind'] == 'orbilink.spatial.status') {
              _status.add(event['message']?.toString() ?? '');
            } else if (event is Map) {
              try {
                _frames.add(SpatialFrame.fromMap(
                    Map<String, dynamic>.from(event)));
              } catch (_) {
                // Descarta frames malformados sem interromper a chamada.
              }
            }
          },
          onError: (_) {},
        );
      }
      return _initialized;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Inicia captura apenas após consentimento explícito do participante.
  Future<bool> startCapture({required bool consentGranted}) async {
    if (!consentGranted) {
      throw StateError('É necessário consentimento para captura espacial.');
    }
    if (!_initialized && !await initialize()) return false;
    try {
      _capturing = await _methods.invokeMethod<bool>(
            'startCapture',
            {'consentGranted': true, 'profile': 'telepresence'},
          ) ??
          false;
      return _capturing;
    } on PlatformException catch (e) {
      lastError = e.message ?? e.code;
      return false;
    }
  }

  /// Inicia captura métrica com ARCore Depth API e fusão temporal de voxels.
  /// Requer dispositivo certificado com suporte à Depth API e Google Play Services for AR.
  Future<bool> startVolumetricCapture({required bool consentGranted}) async {
    if (!consentGranted) {
      throw StateError('É necessário consentimento para captura volumétrica.');
    }
    if (!_initialized && !await initialize()) return false;
    try {
      _volumetric = await _methods.invokeMethod<bool>(
            'startVolumetricCapture',
            {'consentGranted': true, 'profile': 'human_scan'},
          ) ?? false;
      return _volumetric;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopCapture() async {
    if (!_initialized) return;
    try {
      await _methods.invokeMethod<void>('stopCapture');
    } on PlatformException {
      // A chamada de vídeo continua mesmo se o módulo espacial falhar.
    }
    _capturing = false;
    _volumetric = false;
  }

  Future<void> dispose() async {
    await stopCapture();
    await _subscription?.cancel();
    if (!_frames.isClosed) await _frames.close();
    if (!_status.isClosed) await _status.close();
  }
}

/// Frame de geometria humana reconstruída pelo módulo nativo.
/// Coordenadas em metros no espaço local; índices triangulares referem-se
/// à lista de vértices. Não contém imagem RGB nem identificadores pessoais.
class SpatialFrame {
  final int sequence;
  final int timestampUs;
  final List<double> vertices;
  final List<int> triangleIndices;
  final List<double> blendShapes;
  final List<double> poseMatrix;

  const SpatialFrame({
    required this.sequence,
    required this.timestampUs,
    required this.vertices,
    required this.triangleIndices,
    required this.blendShapes,
    required this.poseMatrix,
  });

  factory SpatialFrame.fromMap(Map<String, dynamic> map) {
    final vertices = _doubleList(map['vertices']);
    final triangles = _intList(map['triangleIndices']);
    final blendShapes = _doubleList(map['blendShapes'] ?? const []);
    final pose = _doubleList(map['poseMatrix'] ?? const []);
    if (vertices.isEmpty || vertices.length % 3 != 0) {
      throw const FormatException('Lista de vértices inválida.');
    }
    if (vertices.length > 300000 || triangles.length > 600000) {
      throw const FormatException('Frame excede o limite de geometria.');
    }
    if (triangles.any((i) => i < 0 || i >= vertices.length ~/ 3)) {
      throw const FormatException('Índice de triângulo fora dos vértices.');
    }
    if (pose.isNotEmpty && pose.length != 16) {
      throw const FormatException('Matriz de pose deve ter 16 valores.');
    }
    return SpatialFrame(
      sequence: (map['sequence'] as num?)?.toInt() ?? 0,
      timestampUs: (map['timestampUs'] as num?)?.toInt() ?? 0,
      vertices: vertices,
      triangleIndices: triangles,
      blendShapes: blendShapes,
      poseMatrix: pose,
    );
  }

  static List<double> _doubleList(dynamic value) {
    if (value is! List) throw const FormatException('Array numérico esperado.');
    return value.map((v) {
      if (v is! num || !v.toDouble().isFinite) {
        throw const FormatException('Valor geométrico inválido.');
      }
      return v.toDouble();
    }).toList(growable: false);
  }

  static List<int> _intList(dynamic value) {
    if (value is! List) throw const FormatException('Array de índices esperado.');
    return value.map((v) {
      if (v is! num || v.toInt() != v) {
        throw const FormatException('Índice geométrico inválido.');
      }
      return v.toInt();
    }).toList(growable: false);
  }
}

/// Serialização de frames para o canal de dados WebRTC. Em produção, este
/// contrato deve evoluir para um codec binário quantizado e fragmentado.
Map<String, dynamic> spatialFrameToWire(SpatialFrame frame) => {
  'kind': 'orbilink.spatial.frame',
  'sequence': frame.sequence,
  'timestampUs': frame.timestampUs,
  'vertices': frame.vertices,
  'triangleIndices': frame.triangleIndices,
  'blendShapes': frame.blendShapes,
  'poseMatrix': frame.poseMatrix,
};

SpatialFrame? spatialFrameFromWire(Map<String, dynamic> map) {
  if (map['kind'] != 'orbilink.spatial.frame') return null;
  return SpatialFrame.fromMap(map);
}
