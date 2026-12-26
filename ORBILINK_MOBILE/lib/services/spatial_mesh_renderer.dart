import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'spatial_reconstruction_engine.dart';

/// Renderizador 3D por projeção em perspetiva. Desenha apenas geometria real
/// recebida do motor espacial; não cria rosto, corpo ou avatar sintético.
class SpatialMeshView extends StatelessWidget {
  final SpatialFrame? frame;
  const SpatialMeshView({super.key, required this.frame});

  @override
  Widget build(BuildContext context) {
    if (frame == null || frame!.vertices.isEmpty) {
      return const Center(child: Text('A aguardar geometria 3D real…', style: TextStyle(color: Colors.white70)));
    }
    return CustomPaint(painter: _MeshPainter(frame!), size: Size.infinite);
  }
}

class _MeshPainter extends CustomPainter {
  final SpatialFrame frame;
  _MeshPainter(this.frame);

  @override
  void paint(Canvas canvas, Size size) {
    final v = frame.vertices;
    final points = <Offset>[];
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    for (var i = 0; i < v.length; i += 3) {
      final z = v[i + 2];
      final depth = (2.4 - z).clamp(0.35, 4.0);
      final x = v[i] / depth;
      final y = v[i + 1] / depth;
      points.add(Offset(x, y));
      minX = math.min(minX, x); maxX = math.max(maxX, x);
      minY = math.min(minY, y); maxY = math.max(maxY, y);
    }
    final w = math.max(maxX - minX, 0.001), h = math.max(maxY - minY, 0.001);
    final scale = math.min(size.width * .82 / w, size.height * .82 / h);
    final projected = points.map((p) => Offset(size.width / 2 + (p.dx - (minX + maxX) / 2) * scale, size.height / 2 - (p.dy - (minY + maxY) / 2) * scale)).toList();
    final indices = frame.triangleIndices;
    if (indices.length < 3) {
      final pointPaint = Paint()..color = const Color(0xFF48D9CE)..style = PaintingStyle.fill;
      for (final point in projected) { canvas.drawCircle(point, 1.25, pointPaint); }
      return;
    }
    final paint = Paint()..color = const Color(0xFF48D9CE)..style = PaintingStyle.stroke..strokeWidth = .65;
    for (var i = 0; i + 2 < indices.length; i += 3) {
      final a = indices[i], b = indices[i + 1], c = indices[i + 2];
      if (a >= projected.length || b >= projected.length || c >= projected.length) continue;
      final path = Path()..moveTo(projected[a].dx, projected[a].dy)..lineTo(projected[b].dx, projected[b].dy)..lineTo(projected[c].dx, projected[c].dy)..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MeshPainter oldDelegate) => oldDelegate.frame.sequence != frame.sequence;
}
