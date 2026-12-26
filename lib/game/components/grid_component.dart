import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flame/components.dart';
import 'package:flame/events.dart';

import '../../data/models/level.dart';
import '../../data/models/arrow.dart';
import '../../core/app_themes.dart';
import '../game_state.dart';
import 'arrow_component.dart';

class GridComponent extends PositionComponent with TapCallbacks {
  final GameState gameState;
  double cellSize;

  final Map<String, ArrowComponent> _activeComponents = {};
  String? _pressedArrowId;
  late Set<String> _mask;
  int _lastOrphanRevision = -1;
  int _lastBoardRevision = -1;

  static final Paint _orphanFillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _orphanStrokePaint = Paint()..style = PaintingStyle.stroke;
  static final Paint _orphanLinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  static final Paint _orphanArrowheadPaint = Paint()..style = PaintingStyle.fill;
  static Path? _cachedOrphanArrowheadPath;
  static double _cachedOrphanArrowheadCs = -1;

  ui.Picture? _cachedStaticGridPicture;
  ui.Picture? _cachedArrowsPicture;
  bool _arrowsPictureDirty = true;
  double _entryTime = 0.0;
  bool _entryCompleted = false;

  void _invalidateStaticGrid() {
    _cachedStaticGridPicture?.dispose();
    _cachedStaticGridPicture = null;
  }

  void _invalidateArrows() {
    _cachedArrowsPicture?.dispose();
    _cachedArrowsPicture = null;
    _arrowsPictureDirty = true;
  }

  @override
  void onRemove() {
    _invalidateStaticGrid();
    _invalidateArrows();
    super.onRemove();
  }

  GridComponent({
    required this.gameState,
    required this.cellSize,
    required Vector2 position,
  }) : super(
          position: position,
          size: Vector2(gameState.level.cols * cellSize, gameState.level.rows * cellSize),
        );

  @override
  bool containsLocalPoint(Vector2 point) {
    if (!gameState.assistMode) {
      return super.containsLocalPoint(point);
    }
    return point.x >= -cellSize &&
        point.x <= size.x + cellSize &&
        point.y >= -cellSize &&
        point.y <= size.y + cellSize;
  }

  ArrowComponent _activateArrow(ArrowModel arrow) {
    final existing = _activeComponents[arrow.id];
    if (existing != null) return existing;
    late final ArrowComponent comp;
    comp = ArrowComponent(
      arrowModel: arrow,
      cellSize: cellSize,
      gameState: gameState,
      onExitCompleted: () {
        _activeComponents.remove(arrow.id);
        _invalidateArrows();
      },
      onIdleRestored: () {
        if (_activeComponents.remove(arrow.id) != null) {
          comp.removeFromParent();
          _invalidateArrows();
        }
      },
    )..position = Vector2.zero();
    _activeComponents[arrow.id] = comp;
    add(comp);
    _invalidateArrows();
    return comp;
  }

  @override
  void onTapDown(TapDownEvent event) {
    final localPos = event.localPosition;
    final c = (localPos.x / cellSize).floor();
    final r = (localPos.y / cellSize).floor();
    final arrow = gameState.arrowAtCell(r, c);
    if (arrow == null || arrow.state != ArrowState.idle) {
      _pressedArrowId = null;
      return;
    }
    _pressedArrowId = arrow.id;
    _activateArrow(arrow).handleTapDown();
  }

  @override
  void onTapUp(TapUpEvent event) {
    final pressedId = _pressedArrowId;
    _pressedArrowId = null;
    if (pressedId != null) {
      _activeComponents[pressedId]?.handleTapUp();
      return;
    }

    if (!gameState.assistMode) return;

    final localPos = event.localPosition;
    final c = (localPos.x / cellSize).floor();
    final r = (localPos.y / cellSize).floor();
    final rows = gameState.level.rows;
    final cols = gameState.level.cols;

    if (r < -1 || r > rows || c < -1 || c > cols) return;
    if (gameState.arrowAtCell(r, c) != null) return;

    const neighbors = [
      [-1, -1],
      [-1, 0],
      [-1, 1],
      [0, -1],
      [0, 1],
      [1, -1],
      [1, 0],
      [1, 1],
    ];

    final maxDistSq = cellSize * cellSize;
    ArrowModel? closestArrow;
    double minDistanceSq = double.infinity;

    for (final n in neighbors) {
      final nr = r + n[0];
      final nc = c + n[1];
      if (nr < 0 || nr >= rows || nc < 0 || nc >= cols) continue;

      final arrow = gameState.arrowAtCell(nr, nc);
      if (arrow == null || arrow.state != ArrowState.idle) continue;

      final minX = nc * cellSize;
      final maxX = minX + cellSize;
      final minY = nr * cellSize;
      final maxY = minY + cellSize;

      final dx = localPos.x < minX
          ? minX - localPos.x
          : (localPos.x > maxX ? localPos.x - maxX : 0.0);
      final dy = localPos.y < minY
          ? minY - localPos.y
          : (localPos.y > maxY ? localPos.y - maxY : 0.0);
      final distSq = dx * dx + dy * dy;

      if (distSq <= maxDistSq && distSq < minDistanceSq) {
        minDistanceSq = distSq;
        closestArrow = arrow;
      }
    }

    if (closestArrow != null) {
      _activateArrow(closestArrow).triggerMove();
    }
  }

  @override
  void onTapCancel(TapCancelEvent event) {
    final pressedId = _pressedArrowId;
    _pressedArrowId = null;
    if (pressedId != null) {
      _activeComponents[pressedId]?.handleTapCancel();
    }
  }

  @override
  Future<void> onLoad() async {
    size = Vector2(gameState.level.cols * cellSize, gameState.level.rows * cellSize);
    scale = Vector2.all(0.0);
    _mask = gameState.level.mask;
    _lastOrphanRevision = -1;
    _lastBoardRevision = -1;
    _invalidateStaticGrid();
    _invalidateArrows();
  }

  void rebuild() {
    removeAll(children.whereType<ArrowComponent>());
    _activeComponents.clear();
    _pressedArrowId = null;
    _mask = gameState.level.mask;
    _lastOrphanRevision = -1;
    _lastBoardRevision = -1;
    _invalidateStaticGrid();
    _invalidateArrows();
  }

  void resize(double newCellSize) {
    cellSize = newCellSize;
    size = Vector2(gameState.level.cols * cellSize, gameState.level.rows * cellSize);
    for (final comp in _activeComponents.values) {
      comp.updateCellSize(cellSize);
    }
    _invalidateStaticGrid();
    _invalidateArrows();
  }

  void _recacheStaticGrid(ThemeColors themeColors) {
    _cachedStaticGridPicture?.dispose();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final cs = cellSize;
    final dotColor = themeColors.arrowColor;

    if (gameState.level.maskShape != MaskShape.square) {
      final tilePaint = Paint()
        ..color = dotColor.withValues(alpha: 0.04)
        ..style = PaintingStyle.fill;
      for (final cellKey in _mask) {
        final comma = cellKey.indexOf(',');
        final r = int.parse(cellKey.substring(0, comma));
        final c = int.parse(cellKey.substring(comma + 1));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
                c * cs + cs * 0.04, r * cs + cs * 0.04, cs * 0.92, cs * 0.92),
            Radius.circular(cs * 0.16),
          ),
          tilePaint,
        );
      }
    }

    final rows = gameState.level.rows;
    final cols = gameState.level.cols;
    if (gameState.activeRedirectorCount > 0) {
      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          final type = gameState.orphanTypeAt(r, c);
          if (type != null && type != OrphanDotType.neutral) {
            drawOrphanDot(
              canvas,
              Offset((c + 0.5) * cs, (r + 0.5) * cs),
              type,
              cs,
              themeColors,
            );
          }
        }
      }
    }

    _cachedStaticGridPicture = recorder.endRecording();
    _lastOrphanRevision = gameState.orphanRevision;
  }

  void _recacheArrows(ThemeColors themeColors) {
    _cachedArrowsPicture?.dispose();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final cs = cellSize;

    for (final arrow in gameState.arrows) {
      if (_activeComponents.containsKey(arrow.id)) continue;
      if (arrow.state == ArrowState.sliding) continue;
      ArrowComponent.drawStaticArrow(canvas, arrow, cs, themeColors);
    }

    _cachedArrowsPicture = recorder.endRecording();
    _lastBoardRevision = gameState.boardRevision;
    _arrowsPictureDirty = false;
  }

  final List<_Shockwave> _shockwaves = [];

  void addShockwave(Offset center, Color color) {
    _shockwaves.add(_Shockwave(center: center, color: color));
  }

  @override
  void render(Canvas canvas) {
    final cs = cellSize;
    final themeColors = AppThemes.getThemeColors(gameState.theme);

    if (_cachedStaticGridPicture == null ||
        _lastOrphanRevision != gameState.orphanRevision) {
      _recacheStaticGrid(themeColors);
    }
    canvas.drawPicture(_cachedStaticGridPicture!);

    for (final sw in _shockwaves) {
      sw.render(canvas, cs);
    }

    if (_cachedArrowsPicture == null ||
        _arrowsPictureDirty ||
        _lastBoardRevision != gameState.boardRevision) {
      _recacheArrows(themeColors);
    }
    canvas.drawPicture(_cachedArrowsPicture!);

    super.render(canvas);
  }

  static void drawOrphanDot(
      Canvas canvas, Offset center, OrphanDotType type, double cs, ThemeColors themeColors) {
    if (type == OrphanDotType.neutral) return;

    _orphanFillPaint.color =
        themeColors.isLight ? const Color(0xFFE2E8F0) : const Color(0xFF2A2A2A);
    canvas.drawCircle(center, cs * 0.38, _orphanFillPaint);

    _orphanStrokePaint
      ..color = themeColors.arrowColor
          .withValues(alpha: themeColors.isLight ? 0.25 : 0.4)
      ..strokeWidth = cs * 0.04;
    canvas.drawCircle(center, cs * 0.38, _orphanStrokePaint);

    final ArrowDirection dir;
    switch (type) {
      case OrphanDotType.up:    dir = ArrowDirection.up;    break;
      case OrphanDotType.down:  dir = ArrowDirection.down;  break;
      case OrphanDotType.left:  dir = ArrowDirection.left;  break;
      case OrphanDotType.right: dir = ArrowDirection.right; break;
      default: return;
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(dir.rotationRadians);

    _orphanLinePaint
      ..color = themeColors.arrowColor
      ..strokeWidth = cs * 0.06;
    canvas.drawLine(Offset(-cs * 0.18, 0), Offset(cs * 0.08, 0), _orphanLinePaint);

    if (_cachedOrphanArrowheadPath == null || _cachedOrphanArrowheadCs != cs) {
      _cachedOrphanArrowheadCs = cs;
      _cachedOrphanArrowheadPath = Path()
        ..moveTo(cs * 0.24, 0)
        ..lineTo(cs * 0.02, -cs * 0.14)
        ..lineTo(cs * 0.08, 0)
        ..lineTo(cs * 0.02, cs * 0.14)
        ..close();
    }

    _orphanArrowheadPaint.color = themeColors.arrowColor;
    canvas.drawPath(_cachedOrphanArrowheadPath!, _orphanArrowheadPaint);

    canvas.restore();
  }

  @override
  void update(double dt) {
    super.update(dt);
    for (int i = _shockwaves.length - 1; i >= 0; i--) {
      _shockwaves[i].update(dt);
      if (_shockwaves[i].isFinished) {
        _shockwaves.removeAt(i);
      }
    }
    if (!_entryCompleted) {
      _entryTime += dt;
      if (_entryTime >= 0.5) {
        scale = Vector2.all(1.0);
        _entryCompleted = true;
      } else {
        final t = _entryTime / 0.5;
        final double bounce = Curves.easeOutBack.transform(t);
        scale = Vector2.all(bounce);
      }
    }
  }
}

class _Shockwave {
  static final Paint _paint = Paint()..style = PaintingStyle.stroke;

  final Offset center;
  final Color color;
  double progress = 0.0;
  final double duration = 0.35;

  _Shockwave({required this.center, required this.color});

  bool get isFinished => progress >= 1.0;

  void update(double dt) {
    progress += dt / duration;
  }

  void render(Canvas canvas, double cs) {
    final t = progress.clamp(0.0, 1.0);
    final radius = cs * (0.3 + 1.2 * t);
    final alpha = (1.0 - t).clamp(0.0, 1.0);

    _paint
      ..color = color.withValues(alpha: alpha * 0.6)
      ..strokeWidth = cs * 0.08 * (1.0 - t * 0.5);

    canvas.drawCircle(center, radius, _paint);
  }
}
