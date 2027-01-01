import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../data/models/arrow.dart';
import '../data/models/level.dart';
import '../core/constants.dart';
import '../core/app_themes.dart';
import '../core/game_mode.dart';

class GameState extends ChangeNotifier {
  static const int _orphanEmpty = 255;

  late LevelModel _currentLevel;
  late List<ArrowModel> _arrows;
  int _lives = AppConstants.maxLives;
  int _livesLost = 0;
  bool _isComplete = false;
  bool _isGameOver = false;
  bool _isDeadlocked = false;
  final GameTheme theme;
  final GameMode gameMode;
  final bool heartRemover;
  final bool assistMode;

  late Map<String, OrphanDotType> _orphanDots;
  late Uint8List _orphanGrid;
  late Int32List _visitStamp;
  int _visitToken = 0;
  int _activeRedirectorCount = 0;
  late Uint16List _board;
  late List<ArrowModel?> _arrowByBoardId;
  final Map<String, int> _arrowIndices = {};
  int boardRevision = 0;
  int orphanRevision = 0;

  final Map<String, List<OrphanDot>> _consumedDotsByArrow = {};

  final void Function() onLevelComplete;
  final void Function() onGameOver;
  final void Function() onLifeLost;
  final void Function()? onDeadlock;
  final void Function()? onCombo;
  final void Function(Offset globalPos, Color color)? onParticleBurst;
  final void Function()? onCameraShake;

  DateTime? _lastExitTime;
  int _comboCount = 0;

  int get comboCount => _comboCount;
  int get activeRedirectorCount => _activeRedirectorCount;

  GameState({
    required LevelModel level,
    required this.theme,
    required this.onLevelComplete,
    required this.onGameOver,
    required this.onLifeLost,
    this.onDeadlock,
    this.gameMode = GameMode.classic,
    this.heartRemover = false,
    this.assistMode = false,
    this.onCombo,
    this.onParticleBurst,
    this.onCameraShake,
  }) {
    _currentLevel = level;
    _arrows = level.arrows.map((a) => a.copyWith()).toList();
    _initOrphans();
    _lives = (gameMode == GameMode.timeAttack || heartRemover) ? 999 : AppConstants.maxLives;
    _initBoard();
  }

  void _initOrphans() {
    final rows = _currentLevel.rows;
    final cols = _currentLevel.cols;
    final size = rows * cols;
    _orphanDots = {for (final od in _currentLevel.orphanDots) od.key: od.type};
    _orphanGrid = Uint8List(size)..fillRange(0, size, _orphanEmpty);
    _visitStamp = Int32List(size);
    _visitToken = 0;
    _activeRedirectorCount = 0;
    for (final od in _currentLevel.orphanDots) {
      final idx = od.row * cols + od.col;
      _orphanGrid[idx] = od.type.index;
      if (od.type != OrphanDotType.neutral) {
        _activeRedirectorCount++;
      }
    }
    orphanRevision++;
  }

  void _initBoard() {
    final rows = _currentLevel.rows;
    final cols = _currentLevel.cols;
    _board = Uint16List(rows * cols);
    _arrowByBoardId = List<ArrowModel?>.filled(_arrows.length + 1, null);
    _arrowIndices.clear();
    for (int i = 0; i < _arrows.length; i++) {
      final id = i + 1;
      _arrowIndices[_arrows[i].id] = id;
      _arrowByBoardId[id] = _arrows[i];
      for (final pt in _arrows[i].path) {
        _board[pt[0] * cols + pt[1]] = id;
      }
    }
    boardRevision++;
  }

  ArrowModel? arrowAtCell(int r, int c) {
    final rows = _currentLevel.rows;
    final cols = _currentLevel.cols;
    if (r < 0 || r >= rows || c < 0 || c >= cols) return null;
    final val = _board[r * cols + c];
    if (val == 0 || val >= _arrowByBoardId.length) return null;
    return _arrowByBoardId[val];
  }

  OrphanDotType? orphanTypeAt(int r, int c) {
    final rows = _currentLevel.rows;
    final cols = _currentLevel.cols;
    if (r < 0 || r >= rows || c < 0 || c >= cols) return null;
    final val = _orphanGrid[r * cols + c];
    if (val == _orphanEmpty) return null;
    return OrphanDotType.values[val];
  }

  bool isCellOccupied(int r, int c, [String? ignoreArrowId]) {
    final cols = _currentLevel.cols;
    final val = _board[r * cols + c];
    if (val == 0) return false;
    if (ignoreArrowId != null && val == (_arrowIndices[ignoreArrowId] ?? 0)) {
      return false;
    }
    return true;
  }

  List<ArrowModel> get arrows => _arrows;
  int get lives => _lives;
  int get livesLost => _livesLost;
  bool get isComplete => _isComplete;
  bool get isGameOver => _isGameOver;
  bool get isDeadlocked => _isDeadlocked;
  LevelModel get level => _currentLevel;

  Map<String, OrphanDotType> get orphanDots => _orphanDots;

  void handleArrowExitCompleted(String arrowId) {
    _arrows.removeWhere((a) => a.id == arrowId);
    _consumedDotsByArrow.remove(arrowId);
    final boardId = _arrowIndices[arrowId];
    if (boardId != null && boardId < _arrowByBoardId.length) {
      _arrowByBoardId[boardId] = null;
    }
    boardRevision++;

    if (_arrows.isEmpty) {
      _isComplete = true;
      onLevelComplete();
    } else {
      if (checkDeadlock()) {
        _isDeadlocked = true;
        _isGameOver = true;
        onDeadlock?.call();
      }
    }
    notifyListeners();
  }

  bool checkDeadlock() {
    if (_arrows.isEmpty) return false;

    for (final arrow in _arrows) {
      final exit = _computeExitInfo(arrow);
      if (!exit.blocked) {
        return false;
      }
    }
    return true;
  }

  bool isArrowBlocked(String arrowId) {
    final index = _arrows.indexWhere((a) => a.id == arrowId);
    if (index == -1) return true;
    final arrow = _arrows[index];
    return _computeExitInfo(arrow).blocked;
  }

  List<OrphanDot> getConsumedDotsForArrow(String arrowId) {
    return _consumedDotsByArrow[arrowId] ?? const [];
  }

  void _recordConsumedDots(String arrowId, List<int> consumedIndices) {
    if (consumedIndices.isEmpty) return;
    final cols = _currentLevel.cols;
    final dots = <OrphanDot>[];
    for (final idx in consumedIndices) {
      final typeVal = _orphanGrid[idx];
      final type = typeVal == _orphanEmpty
          ? OrphanDotType.neutral
          : OrphanDotType.values[typeVal];
      dots.add(OrphanDot(
        row: idx ~/ cols,
        col: idx % cols,
        type: type,
      ));
    }
    _consumedDotsByArrow[arrowId] = dots;
  }

  TapResult tapArrow(String arrowId) {
    if (_isComplete || _isGameOver) return TapResult.ignored;

    final index = _arrows.indexWhere((a) => a.id == arrowId);
    if (index == -1) return TapResult.ignored;

    final arrow = _arrows[index];
    if (arrow.state != ArrowState.idle) {
      return TapResult.ignored;
    }

    final exitInfo = _computeExitInfo(arrow);
    if (exitInfo.blocked) {
      _comboCount = 0;
      onCameraShake?.call();
      return _handleBlocked(index, arrow, arrowId);
    }

    final now = DateTime.now();
    if (_lastExitTime != null && now.difference(_lastExitTime!).inMilliseconds < 1500) {
      _comboCount++;
      if (_comboCount >= 2) {
        onCombo?.call();
      }
    } else {
      _comboCount = 1;
    }
    _lastExitTime = now;

    final updated = arrow.copyWith(state: ArrowState.sliding);
    _arrows[index] = updated;
    final boardId = _arrowIndices[arrowId];
    if (boardId != null && boardId < _arrowByBoardId.length) {
      _arrowByBoardId[boardId] = null;
    }
    final cols = _currentLevel.cols;
    for (final pt in arrow.path) {
      _board[pt[0] * cols + pt[1]] = 0;
    }
    _recordConsumedDots(arrowId, exitInfo.consumed);

    if (exitInfo.consumed.isNotEmpty) {
      bool removedRedirector = false;
      for (final idx in exitInfo.consumed) {
        final typeVal = _orphanGrid[idx];
        if (typeVal != _orphanEmpty) {
          if (typeVal < OrphanDotType.neutral.index) {
            _activeRedirectorCount--;
            removedRedirector = true;
          }
          _orphanGrid[idx] = _orphanEmpty;
          _orphanDots.remove('${idx ~/ cols},${idx % cols}');
        }
      }
      if (removedRedirector) orphanRevision++;
    }
    boardRevision++;
    notifyListeners();

    return TapResult.exited;
  }

  TapResult _handleBlocked(int index, ArrowModel arrow, String arrowId) {
    final blocked = arrow.copyWith(state: ArrowState.blocked);
    _arrows[index] = blocked;
    final boardId = _arrowIndices[arrowId];
    if (boardId != null && boardId < _arrowByBoardId.length) {
      _arrowByBoardId[boardId] = blocked;
    }
    boardRevision++;
    if (gameMode != GameMode.timeAttack && !heartRemover) {
      _lives--;
      _livesLost++;
      onLifeLost();
    }

    Future.delayed(AppConstants.arrowShakeDuration, () {
      final idx = _arrows.indexWhere((a) => a.id == arrowId);
      if (idx != -1) {
        final idle = _arrows[idx].copyWith(state: ArrowState.idle);
        _arrows[idx] = idle;
        final bId = _arrowIndices[arrowId];
        if (bId != null && bId < _arrowByBoardId.length) {
          _arrowByBoardId[bId] = idle;
        }
        boardRevision++;
        notifyListeners();
      }
    });

    if (gameMode != GameMode.timeAttack && !heartRemover && _lives <= 0) {
      _isGameOver = true;
      onGameOver();
      notifyListeners();
      return TapResult.blocked;
    }

    notifyListeners();
    return TapResult.blocked;
  }

  _ExitInfo _computeExitInfo(ArrowModel arrow) {
    ArrowDirection currentDir = arrow.direction;
    final head = arrow.path[0];
    final rows = _currentLevel.rows;
    final cols = _currentLevel.cols;
    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    List<int>? consumed;
    final arrowVal = _arrowIndices[arrow.id] ?? 0;

    _visitToken++;
    if (_visitToken == 0x7FFFFFFF) {
      _visitStamp.fillRange(0, _visitStamp.length, 0);
      _visitToken = 1;
    }
    final token = _visitToken;

    while (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
      final cellIdx = nr * cols + nc;
      if (_visitStamp[cellIdx] == token) return const _ExitInfo(true);
      _visitStamp[cellIdx] = token;

      final dotVal = _orphanGrid[cellIdx];
      if (dotVal != _orphanEmpty) {
        consumed ??= <int>[];
        consumed.add(cellIdx);
        if (dotVal < 4) {
          currentDir = ArrowDirection.values[dotVal];
        }
      } else {
        final val = _board[cellIdx];
        if (val != 0 && val != arrowVal) {
          return const _ExitInfo(true);
        }
      }

      d = currentDir.delta;
      nr += d[0];
      nc += d[1];
    }
    return _ExitInfo(false, consumed ?? const []);
  }

  void resetLevel() {
    _arrows = _currentLevel.arrows.map((a) => a.copyWith(state: ArrowState.idle)).toList();
    _initOrphans();
    _initBoard();
    _consumedDotsByArrow.clear();
    _lives = (gameMode == GameMode.timeAttack || heartRemover) ? 999 : AppConstants.maxLives;
    _livesLost = 0;
    _isComplete = false;
    _isGameOver = false;
    _isDeadlocked = false;
    notifyListeners();
  }

  void restoreLife() {
    if (_lives < AppConstants.maxLives) {
      _lives++;
      if (_isGameOver && _lives > 0) {
        _isGameOver = false;
      }
      notifyListeners();
    }
  }

  void forceGameOver() {
    _isGameOver = true;
    onGameOver();
    notifyListeners();
  }

  void resumeFromTimeout() {
    _isGameOver = false;
    notifyListeners();
  }
}

enum TapResult { exited, blocked, ignored }

class _ExitInfo {
  final bool blocked;
  final List<int> consumed;
  const _ExitInfo(this.blocked, [this.consumed = const []]);
}
