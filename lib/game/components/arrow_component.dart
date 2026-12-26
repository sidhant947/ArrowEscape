import 'package:flame/components.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio_haptic_helper.dart';
import '../../core/app_themes.dart';
import '../../data/models/arrow.dart';
import '../../data/models/level.dart';
import '../game_state.dart';
import 'grid_component.dart';

class ArrowComponent extends PositionComponent {
  ArrowModel arrowModel;
  double cellSize;
  final GameState gameState;
  final VoidCallback? onExitCompleted;
  final VoidCallback? onIdleRestored;

  bool _isAnimating = false;
  bool _isBlockedAnimating = false;
  double _blockDuration = 0.0;
  double _blockTime = 0.0;
  double _maxBlockSlide = 0.0;
  double _slideOffset = 0.0;

  static const double _kLongPressThreshold = 0.30;
  double _longPressAccum = 0.0;
  bool _isTouchDown = false;
  bool _isPreviewMode = false;
  List<Offset>? _previewPath;
  double _previewPulseTime = 0.0;

  bool _isExiting = false;
  double _exitProgress = 0.0;
  double _exitDuration = 0.35;

  List<Offset>? _deflectedExtension;

  List<Offset>? _cachedPathPx;
  List<Offset>? _cachedTrack;
  List<double>? _cachedDist;
  double? _cachedHeadDist;
  double? _cachedTailDist;
  Path? _cachedBodyPath;
  Path? _cachedCaretPath;
  double _pressScale = 1.0;

  void _invalidateCache() {
    _cachedPathPx = null;
    _cachedTrack = null;
    _cachedDist = null;
    _cachedHeadDist = null;
    _cachedTailDist = null;
    _cachedBodyPath = null;
    _cachedCaretPath = null;
  }

  static final Paint _bodyPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _trailPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _headPaint = Paint()..style = PaintingStyle.fill;

  static final Paint _headStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _previewShadowPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _previewCorePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  ArrowComponent({
    required this.arrowModel,
    required this.cellSize,
    required this.gameState,
    this.onExitCompleted,
    this.onIdleRestored,
  }) : super(size: Vector2(cellSize * gameState.level.cols, cellSize * gameState.level.rows));

  void updateCellSize(double newSize) {
    cellSize = newSize;
    size = Vector2(newSize * gameState.level.cols, newSize * gameState.level.rows);
    _invalidateCache();
  }

  static Color _colorFor(ArrowModel arrow, ThemeColors themeColors, {bool forceBlocked = false}) {
    if (arrow.state == ArrowState.blocked || forceBlocked) {
      return themeColors.isLight
          ? const Color(0xFF94A3B8)
          : const Color(0xFF606060);
    }
    final palette = themeColors.arrowPalette;
    if (palette != null && palette.isNotEmpty) {
      return palette[arrow.id.hashCode.abs() % palette.length];
    }
    return themeColors.arrowColor;
  }

  static Path _buildCaretFor(List<Offset> pts, double cs, double dx, double dy) {
    final tip = pts.first + Offset(dx * cs * 0.35, dy * cs * 0.35);
    final px = -dy, py = dx;
    final hw = cs * 0.22;
    final wingBase = pts.first - Offset(dx * cs * 0.04, dy * cs * 0.04);
    final notch = pts.first + Offset(dx * cs * 0.04, dy * cs * 0.04);
    return Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(wingBase.dx + px * hw, wingBase.dy + py * hw)
      ..lineTo(notch.dx, notch.dy)
      ..lineTo(wingBase.dx - px * hw, wingBase.dy - py * hw)
      ..close();
  }

  static void drawStaticArrow(
      Canvas canvas, ArrowModel arrow, double cs, ThemeColors themeColors) {
    final pathPts = arrow.path;
    if (pathPts.isEmpty) return;

    final pts = List<Offset>.generate(
      pathPts.length,
      (i) => Offset((pathPts[i][1] + 0.5) * cs, (pathPts[i][0] + 0.5) * cs),
      growable: false,
    );

    final mainColor = _colorFor(arrow, themeColors);
    final sw = cs * 0.13;

    final bodyPath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      bodyPath.lineTo(pts[i].dx, pts[i].dy);
    }

    _bodyPaint
      ..color = mainColor
      ..strokeWidth = sw;
    canvas.drawPath(bodyPath, _bodyPaint);

    final d = arrow.direction.delta;
    final caretPath = _buildCaretFor(pts, cs, d[1].toDouble(), d[0].toDouble());
    _headPaint.color = mainColor;
    canvas.drawPath(caretPath, _headPaint);
    _headStrokePaint
      ..color = mainColor
      ..strokeWidth = cs * 0.035;
    canvas.drawPath(caretPath, _headStrokePaint);
  }

  void handleTapDown() {
    _isTouchDown = true;
    _longPressAccum = 0.0;
    _pressScale = 0.93;
    AudioHapticHelper.playClick();
  }

  void handleTapUp() {
    _pressScale = 1.0;
    final wasPreview = _isPreviewMode;
    _isTouchDown = false;
    _longPressAccum = 0.0;
    _isPreviewMode = false;
    _previewPath = null;
    if (wasPreview) {
      onIdleRestored?.call();
      return;
    }
    if (_isAnimating) return;
    triggerMove();
  }

  void handleTapCancel() {
    _pressScale = 1.0;
    _isTouchDown = false;
    _longPressAccum = 0.0;
    _isPreviewMode = false;
    _previewPath = null;
    if (!_isAnimating) {
      onIdleRestored?.call();
    }
  }

  void triggerMove() {
    if (_isAnimating) return;
    _isAnimating = true;

    final result = gameState.tapArrow(arrowModel.id);
    switch (result) {
      case TapResult.exited:
        AudioHapticHelper.playSuccess(combo: gameState.comboCount);
        _startExitAnimation();
        break;
      case TapResult.blocked:
        AudioHapticHelper.playFailure();
        _playBlockAnimation();
        break;
      case TapResult.ignored:
        _isAnimating = false;
        onIdleRestored?.call();
        break;
    }
  }

  void _startExitAnimation() {
    _exitDuration = 0.4 + arrowModel.path.length * 0.08;
    _exitProgress = 0.0;
    _isExiting = true;
    _deflectedExtension = _buildDeflectedExtension();
    _invalidateCache();
  }

  OrphanDotType? _dotAtIncludingConsumed(int r, int c, List<OrphanDot> consumed) {
    for (final dot in consumed) {
      if (dot.row == r && dot.col == c) return dot.type;
    }
    return gameState.orphanTypeAt(r, c);
  }

  List<Offset>? _buildDeflectedExtension() {
    final consumed = gameState.getConsumedDotsForArrow(arrowModel.id);
    if (consumed.isEmpty && gameState.activeRedirectorCount == 0) return null;

    ArrowDirection currentDir = arrowModel.direction;
    final head = arrowModel.path[0];
    final rows = gameState.level.rows;
    final cols = gameState.level.cols;
    final pts = <Offset>[];
    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    final visited = <int>{};
    bool hasDeflection = false;

    while (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
      final idx = nr * cols + nc;
      if (!visited.add(idx)) break;
      pts.add(Offset((nc + 0.5) * cellSize, (nr + 0.5) * cellSize));

      final dotType = _dotAtIncludingConsumed(nr, nc, consumed);
      if (dotType != null && dotType != OrphanDotType.neutral) {
        hasDeflection = true;
        currentDir = ArrowDirection.values[dotType.index];
      }

      d = currentDir.delta;
      nr += d[0];
      nc += d[1];
    }

    if (!hasDeflection) return null;

    final int exitExtCount = (rows > cols ? rows : cols) + 5;
    for (int i = 0; i <= exitExtCount; i++) {
      pts.add(Offset((nc + d[1] * i + 0.5) * cellSize,
          (nr + d[0] * i + 0.5) * cellSize));
    }

    return pts.reversed.toList();
  }

  List<Offset> _buildBlockedExtension() {
    ArrowDirection currentDir = arrowModel.direction;
    final head = arrowModel.path[0];
    final rows = gameState.level.rows;
    final cols = gameState.level.cols;
    final pts = <Offset>[];
    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    final visited = <int>{};

    while (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
      final idx = nr * cols + nc;
      if (!visited.add(idx)) break;

      if (gameState.isCellOccupied(nr, nc, arrowModel.id)) {
        break;
      }

      pts.add(Offset((nc + 0.5) * cellSize, (nr + 0.5) * cellSize));

      final dotType = gameState.orphanTypeAt(nr, nc);
      if (dotType != null && dotType != OrphanDotType.neutral) {
        currentDir = ArrowDirection.values[dotType.index];
      }

      d = currentDir.delta;
      nr += d[0];
      nc += d[1];
    }

    final lastPoint = pts.isNotEmpty
        ? pts.last
        : Offset((head[1] + 0.5) * cellSize, (head[0] + 0.5) * cellSize);
    final overshootPoint = lastPoint + Offset(d[1] * cellSize * 0.25, d[0] * cellSize * 0.25);
    pts.add(overshootPoint);

    return pts.reversed.toList();
  }

  void _playBlockAnimation() {
    _invalidateCache();

    _cachedPathPx ??= arrowModel.path
        .map((pt) => Offset((pt[1] + 0.5) * cellSize, (pt[0] + 0.5) * cellSize))
        .toList();
    final pathPx = _cachedPathPx!;
    final blockedExt = _buildBlockedExtension();
    final track = <Offset>[...blockedExt, ...pathPx];
    final dist = <double>[0.0];
    for (int i = 1; i < track.length; i++) {
      dist.add(dist[i - 1] + (track[i] - track[i - 1]).distance);
    }

    _cachedTrack = track;
    _cachedDist = dist;
    _cachedHeadDist = dist[blockedExt.length];
    _cachedTailDist = dist[blockedExt.length + arrowModel.path.length - 1];

    _maxBlockSlide = _cachedHeadDist!;
    _blockDuration = 0.12 + (blockedExt.length - 1) * 0.06;
    _blockTime = 0.0;
    _isBlockedAnimating = true;
  }

  @override
  void update(double dt) {
    super.update(dt);

    if (_isTouchDown && !_isAnimating && !_isExiting) {
      _longPressAccum += dt;
      if (!_isPreviewMode && _longPressAccum >= _kLongPressThreshold) {
        _isPreviewMode = true;
        _previewPath = _buildPreviewPath();
        AudioHapticHelper.playClick();
      }
      if (_isPreviewMode) {
        _previewPulseTime += dt * 4.0;
      }
    } else {
      _previewPulseTime = 0.0;
    }

    if (_isExiting) {
      _exitProgress += dt / _exitDuration;
      if (_exitProgress >= 1.0) {
        removeFromParent();
        gameState.handleArrowExitCompleted(arrowModel.id);
        onExitCompleted?.call();
        return;
      }
    }

    if (_isBlockedAnimating) {
      _blockTime += dt;
      final half = _blockDuration * 0.4;
      if (_blockTime < half) {
        final t = _blockTime / half;
        _slideOffset = Curves.easeOutBack.transform(t) * _maxBlockSlide;
      } else if (_blockTime < _blockDuration) {
        final t = (_blockTime - half) / (_blockDuration - half);
        _slideOffset = (1.0 - Curves.elasticOut.transform(t)) * _maxBlockSlide;
      } else {
        _slideOffset = 0.0;
        _isBlockedAnimating = false;
        _isAnimating = false;
        _invalidateCache();
        onIdleRestored?.call();
      }
    }
  }

  @override
  void render(Canvas canvas) {
    if (arrowModel.path.isEmpty) return;

    final bool isAnimatingNow = _isExiting || _isBlockedAnimating;
    final bool hasPressScale = _pressScale != 1.0;

    if (hasPressScale) {
      final head = arrowModel.path[0];
      final center = Offset((head[1] + 0.5) * cellSize, (head[0] + 0.5) * cellSize);
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(_pressScale, _pressScale);
      canvas.translate(-center.dx, -center.dy);
    }

    _cachedPathPx ??= arrowModel.path
        .map((pt) => Offset((pt[1] + 0.5) * cellSize, (pt[0] + 0.5) * cellSize))
        .toList();
    final pathPx = _cachedPathPx!;

    final List<Offset> pts;
    final themeColors = AppThemes.getThemeColors(gameState.theme);

    if (isAnimatingNow) {
      if (_cachedTrack == null) {
        final delta = arrowModel.direction.delta;
        final headPx = pathPx.first;

        final track = <Offset>[];
        final int extCount;
        if (_deflectedExtension != null) {
          track.addAll(_deflectedExtension!);
          extCount = _deflectedExtension!.length;
        } else {
          final maxDim = gameState.level.rows > gameState.level.cols
              ? gameState.level.rows
              : gameState.level.cols;
          extCount = maxDim + 2;
          for (int i = extCount; i >= 1; i--) {
            track.add(headPx + Offset(delta[1] * i * cellSize, delta[0] * i * cellSize));
          }
        }
        track.addAll(pathPx);
        _cachedTrack = track;

        final dist = <double>[0.0];
        for (int i = 1; i < track.length; i++) {
          dist.add(dist[i - 1] + (track[i] - track[i - 1]).distance);
        }
        _cachedDist = dist;
        _cachedHeadDist = dist[extCount];
        _cachedTailDist = dist[extCount + arrowModel.path.length - 1];
      }

      final track = _cachedTrack!;
      final dist = _cachedDist!;
      final headDist = _cachedHeadDist!;
      final tailDist = _cachedTailDist!;

      final double animHead, animTail;
      if (_isExiting) {
        final traveled = (_exitProgress * tailDist).clamp(0.0, tailDist);
        animHead = (headDist - traveled).clamp(0.0, headDist);
        animTail = (tailDist - traveled).clamp(0.0, tailDist);
      } else {
        final traveled = _slideOffset.clamp(0.0, tailDist);
        animHead = (headDist - traveled).clamp(0.0, headDist);
        animTail = (tailDist - traveled).clamp(0.0, tailDist);
      }

      pts = _slice(track, dist, animHead, animTail);

      if (_isExiting) {
        final consumedDots = gameState.getConsumedDotsForArrow(arrowModel.id);
        for (final dot in consumedDots) {
          if (dot.type == OrphanDotType.neutral) continue;
          final dotPx = Offset((dot.col + 0.5) * cellSize, (dot.row + 0.5) * cellSize);
          double? dotDist;
          for (int i = 0; i < track.length; i++) {
            if ((track[i] - dotPx).distanceSquared < 0.01) {
              dotDist = dist[i];
              break;
            }
          }
          if (dotDist != null && animHead > dotDist) {
            GridComponent.drawOrphanDot(canvas, dotPx, dot.type, cellSize, themeColors);
          }
        }
      }
    } else {
      pts = pathPx;
    }

    if (pts.isEmpty) {
      if (hasPressScale) canvas.restore();
      return;
    }

    final mainColor = _colorFor(arrowModel, themeColors, forceBlocked: _isBlockedAnimating);
    final sw = cellSize * 0.13;

    final Path bodyPath;
    if (isAnimatingNow) {
      bodyPath = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        bodyPath.lineTo(pts[i].dx, pts[i].dy);
      }
    } else {
      if (_cachedBodyPath == null) {
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (int i = 1; i < pts.length; i++) {
          path.lineTo(pts[i].dx, pts[i].dy);
        }
        _cachedBodyPath = path;
      }
      bodyPath = _cachedBodyPath!;
    }

    if (isAnimatingNow) {
      _trailPaint
        ..color = mainColor.withValues(alpha: 0.15)
        ..strokeWidth = sw * 2.0;
      canvas.drawPath(bodyPath, _trailPaint);
    }

    _bodyPaint
      ..color = mainColor
      ..strokeWidth = sw;
    canvas.drawPath(bodyPath, _bodyPaint);

    _drawHead(canvas, pts, mainColor, isAnimatingNow);

    if (_isPreviewMode) {
      final preview = _previewPath;
      if (preview != null && preview.length >= 2) {
        final isBlocked = gameState.isArrowBlocked(arrowModel.id);
        _drawPreviewPath(canvas, preview, isBlocked, themeColors);
      }
    }

    if (hasPressScale) {
      canvas.restore();
    }
  }

  void _drawHead(Canvas canvas, List<Offset> pts, Color mainColor, bool isAnimatingNow) {
    final Path caretPath;
    if (isAnimatingNow) {
      caretPath = _buildCaretPath(pts);
    } else {
      _cachedCaretPath ??= _buildCaretPath(pts);
      caretPath = _cachedCaretPath!;
    }

    _headPaint.color = mainColor;
    canvas.drawPath(caretPath, _headPaint);

    _headStrokePaint
      ..color = mainColor
      ..strokeWidth = cellSize * 0.035;
    canvas.drawPath(caretPath, _headStrokePaint);
  }

  Path _buildCaretPath(List<Offset> pts) {
    final double dx, dy;
    if (_isExiting || _isBlockedAnimating) {
      final prev = pts.length > 1 ? pts[1] : pts.first;
      final dv = pts.first - prev;
      final len = dv.distance;
      if (len > 0.01) {
        dx = dv.dx / len;
        dy = dv.dy / len;
      } else {
        final d = arrowModel.direction.delta;
        dx = d[1].toDouble();
        dy = d[0].toDouble();
      }
    } else {
      final d = arrowModel.direction.delta;
      dx = d[1].toDouble();
      dy = d[0].toDouble();
    }
    return _buildCaretFor(pts, cellSize, dx, dy);
  }

  List<Offset>? _buildPreviewPath() {
    ArrowDirection currentDir = arrowModel.direction;
    final head = arrowModel.path[0];
    final rows = gameState.level.rows;
    final cols = gameState.level.cols;
    final pts = <Offset>[
      Offset((head[1] + 0.5) * cellSize, (head[0] + 0.5) * cellSize),
    ];

    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    final visited = <int>{};

    while (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
      final idx = nr * cols + nc;
      if (!visited.add(idx)) break;
      pts.add(Offset((nc + 0.5) * cellSize, (nr + 0.5) * cellSize));

      final dotType = gameState.orphanTypeAt(nr, nc);
      if (dotType != null && dotType != OrphanDotType.neutral) {
        currentDir = ArrowDirection.values[dotType.index];
      }

      d = currentDir.delta;
      nr += d[0];
      nc += d[1];
    }

    for (int i = 1; i <= 2; i++) {
      pts.add(Offset((nc + d[1] * i + 0.5) * cellSize,
          (nr + d[0] * i + 0.5) * cellSize));
    }

    return pts.isEmpty ? null : pts;
  }

  void _drawPreviewPath(
      Canvas canvas, List<Offset> preview, bool isBlocked, ThemeColors themeColors) {
    if (preview.length < 2) return;

    final rawPath = Path()..moveTo(preview.first.dx, preview.first.dy);
    for (int i = 1; i < preview.length; i++) {
      rawPath.lineTo(preview[i].dx, preview[i].dy);
    }

    final Color shadowColor = isBlocked
        ? (themeColors.isLight ? const Color(0xFFCBD5E1) : const Color(0xFF808080))
        : (themeColors.isLight
            ? themeColors.accentColor.withValues(alpha: 0.3)
            : Colors.white);

    final Color coreColor = isBlocked
        ? (themeColors.isLight ? const Color(0xFF94A3B8) : const Color(0xFF606060))
        : (themeColors.isLight ? themeColors.accentColor : Colors.white);

    final double pulse = 0.85 + 0.15 * (1.0 + (0.5 * _previewPulseTime).abs());

    _previewShadowPaint
      ..color = shadowColor.withValues(alpha: (0.25 * pulse).clamp(0.05, 0.4))
      ..strokeWidth = cellSize * 0.45 * pulse;
    canvas.drawPath(rawPath, _previewShadowPaint);

    _previewCorePaint
      ..color = coreColor
      ..strokeWidth = cellSize * 0.08;
    canvas.drawPath(rawPath, _previewCorePaint);
  }

  List<Offset> _slice(
      List<Offset> track, List<double> dist, double from, double to) {
    if (from >= to) {
      if (from == to && track.isNotEmpty) {
        return [_lerp(track, dist, from)];
      }
      return [];
    }
    final pts = <Offset>[_lerp(track, dist, from)];
    for (int i = 0; i < dist.length; i++) {
      if (dist[i] > from && dist[i] < to) pts.add(track[i]);
    }
    pts.add(_lerp(track, dist, to));
    return pts;
  }

  Offset _lerp(List<Offset> track, List<double> dist, double s) {
    if (s <= dist.first) return track.first;
    if (s >= dist.last) return track.last;
    for (int i = 0; i < dist.length - 1; i++) {
      if (s >= dist[i] && s <= dist[i + 1]) {
        final t = (s - dist[i]) / (dist[i + 1] - dist[i]);
        return Offset.lerp(track[i], track[i + 1], t)!;
      }
    }
    return track.last;
  }
}
