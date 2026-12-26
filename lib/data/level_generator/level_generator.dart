import 'dart:math';
import 'dart:typed_data';
import '../models/arrow.dart';
import '../models/level.dart';
import '../../core/constants.dart';
import 'solver.dart';
import 'mask_generator.dart';

class LevelGenerator {
  static LevelModel generateLevel(int levelNumber) {
    final type = AppConstants.levelTypeFor(levelNumber);
    final (cols, rows) = AppConstants.dimensionsForLevel(levelNumber);
    final rng = Random(levelNumber);

    final maskShape = _shapeFor(type, rng);
    final mask = (type == LevelType.normal && (cols != rows))
        ? MaskGenerator.rectMask(cols, rows)
        : MaskGenerator.shapeByName(maskShape.name, cols, rng);
    final params = _paramsFor(levelNumber, type, cols, rows, mask);

    return _generateReverse(
      levelNumber: levelNumber,
      rows: rows,
      cols: cols,
      mask: mask,
      params: params,
      type: type,
      rng: rng,
      maskShape: maskShape,
    );
  }

  static LevelModel generateRandomLevel({required String difficulty, int? seed}) {
    final rng = Random(seed ?? DateTime.now().microsecondsSinceEpoch);
    final effectiveLevel = switch (difficulty) {
      'easy' => 24,
      'medium' => 79,
      'hard' => 199,
      'master' => 399,
      'expert' => 999,
      _ => 24,
    };
    final (cols, rows) = AppConstants.dimensionsForDifficulty(difficulty);
    final mask = MaskGenerator.rectMask(cols, rows);
    final params = _paramsFor(effectiveLevel, LevelType.normal, cols, rows, mask);

    return _generateReverse(
      levelNumber: effectiveLevel,
      rows: rows,
      cols: cols,
      mask: mask,
      params: params,
      type: LevelType.normal,
      rng: rng,
      maskShape: MaskShape.square,
    );
  }

  static const List<int> _nbDr = [-1, 1, 0, 0];
  static const List<int> _nbDc = [0, 0, -1, 1];
  static const int _orphanUnset = 255;
  static const int _orphanNeutral = 4;

  static LevelModel _generateReverse({
    required int levelNumber,
    required int rows,
    required int cols,
    required Set<String> mask,
    required _Params params,
    required LevelType type,
    required Random rng,
    required MaskShape maskShape,
  }) {
    final size = rows * cols;
    final maskLen = mask.length;
    final maskCells = <int>[];
    final maskGrid = Uint8List(size);
    for (final k in mask) {
      final comma = k.indexOf(',');
      final r = int.parse(k.substring(0, comma));
      final c = int.parse(k.substring(comma + 1));
      final idx = r * cols + c;
      maskCells.add(idx);
      maskGrid[idx] = 1;
    }

    final occupiedGrid = Uint8List(size);
    final allExitPathsGrid = Uint8List(size);
    final activeUnblockedCount = Uint16List(size);
    final rowMin = Int32List(rows)..fillRange(0, rows, cols);
    final rowMax = Int32List(rows)..fillRange(0, rows, -1);
    final colMin = Int32List(cols)..fillRange(0, cols, rows);
    final colMax = Int32List(cols)..fillRange(0, cols, -1);
    final pathStamp = Int32List(size);
    int pathToken = 0;
    int occupiedCount = 0;
    final reverseArrows = <ArrowModel>[];
    final activeRays = <_ActiveRay>[];

    final double tangleFactor;
    double baseTangle;
    if (levelNumber <= 14) {
      baseTangle = 0.0;
    } else if (levelNumber <= 30) {
      baseTangle = 0.10;
    } else if (levelNumber <= 60) {
      baseTangle = 0.30;
    } else if (levelNumber <= 150) {
      baseTangle = 0.60;
    } else if (levelNumber <= 300) {
      baseTangle = 0.85;
    } else {
      baseTangle = 1.0;
    }
    if (type == LevelType.boss) {
      baseTangle = (baseTangle + 0.15).clamp(0.15, 1.0);
    } else if (type == LevelType.god) {
      baseTangle = (baseTangle + 0.25).clamp(0.40, 1.0);
    }
    tangleFactor = baseTangle;

    int veryLongMin;
    int longMin;
    int veryLongMax;

    if (levelNumber >= 500) {
      veryLongMin = 14;
      longMin = 8;
      veryLongMax = 22;
    } else if (levelNumber >= 300) {
      veryLongMin = 12;
      longMin = 7;
      veryLongMax = 18;
    } else if (levelNumber >= 150) {
      veryLongMin = 10;
      longMin = 6;
      veryLongMax = 16;
    } else {
      final maxDim = max(rows, cols);
      veryLongMin = 5 + (maxDim ~/ 6);
      longMin = 3 + (maxDim ~/ 10);
      veryLongMax = max(
        veryLongMin + 1,
        (veryLongMin + 4).clamp(veryLongMin + 1, maskLen),
      );
    }

    if (maskShape != MaskShape.square) {
      veryLongMin = max(5, (veryLongMin * 0.8).round());
      longMin = max(3, (longMin * 0.8).round());
      veryLongMax = max(veryLongMin + 1, (veryLongMax * 0.8).round());
    }

    final int minAllowedLen = (levelNumber >= 150 && maskShape == MaskShape.square) ? 4 : 2;
    final bool allowNonGreedy = levelNumber >= 150;
    final bool preferBends = levelNumber >= 30;

    int targetLenForTier(_LenTier tier) {
      switch (tier) {
        case _LenTier.veryLong:
          return veryLongMin + rng.nextInt(max(1, veryLongMax - veryLongMin + 1));
        case _LenTier.long:
          return longMin + rng.nextInt(max(1, veryLongMin - longMin));
        case _LenTier.medium:
          return minAllowedLen + rng.nextInt(max(1, longMin - minAllowedLen + 1));
      }
    }

    void placeArrow(int headRow, int headCol, ArrowDirection dir, List<List<int>> path) {
      final arrowId = 'a_${levelNumber}_${reverseArrows.length}';
      reverseArrows.add(ArrowModel(
        id: arrowId,
        row: headRow,
        col: headCol,
        direction: dir,
        path: path,
      ));

      final d = dir.delta;
      final dr = d[0], dc = d[1];
      int nr = headRow + dr, nc = headCol + dc;
      final hasExit = nr >= 0 && nr < rows && nc >= 0 && nc < cols;
      if (hasExit) {
        activeRays.add(_ActiveRay(headRow, headCol, dir));
        while (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
          final eIdx = nr * cols + nc;
          activeUnblockedCount[eIdx]++;
          allExitPathsGrid[eIdx] = 1;
          nr += dr;
          nc += dc;
        }
      }

      for (final pt in path) {
        final r = pt[0], c = pt[1];
        final idx = r * cols + c;
        if (occupiedGrid[idx] == 0) {
          occupiedGrid[idx] = 1;
          occupiedCount++;
        }
        if (c < rowMin[r]) rowMin[r] = c;
        if (c > rowMax[r]) rowMax[r] = c;
        if (r < colMin[c]) colMin[c] = r;
        if (r > colMax[c]) colMax[c] = r;

        for (int ri = activeRays.length - 1; ri >= 0; ri--) {
          final ray = activeRays[ri];
          if (_blocksExitRay(ray.row, ray.col, ray.dir, r, c)) {
            final rd = ray.dir.delta;
            int rr = ray.row + rd[0], rc = ray.col + rd[1];
            while (rr >= 0 && rr < rows && rc >= 0 && rc < cols) {
              activeUnblockedCount[rr * cols + rc]--;
              rr += rd[0];
              rc += rd[1];
            }
            activeRays[ri] = activeRays.last;
            activeRays.removeLast();
          }
        }
      }
    }

    int veryLongCount = 0;
    int longCount = 0;
    int medCount = 0;
    int failures = 0;
    final int maxFailures = max(180, max(rows, cols) * 10);
    List<_Cand> candidates = <_Cand>[];
    bool candidatesDirty = true;

    while (failures < maxFailures && occupiedCount < maskLen) {
      if (candidatesDirty) {
        candidates = _exitCandidates(
          maskCells,
          occupiedGrid,
          rowMin,
          rowMax,
          colMin,
          colMax,
          rows,
          cols,
        );
        candidatesDirty = false;
      }

      if (candidates.isEmpty) {
        break;
      }

      _shuffleCandidates(candidates, rows, cols, rng, levelNumber);

      final total = veryLongCount + longCount + medCount;
      final _LenTier wantTier;
      if (failures > 8 || occupiedCount >= maskLen * 0.80) {
        wantTier = _LenTier.medium;
      } else if (failures > 4 || occupiedCount >= maskLen * 0.65) {
        wantTier = _LenTier.long;
      } else if (total == 0) {
        wantTier = _LenTier.veryLong;
      } else {
        final vlRatio = veryLongCount / total;
        final lRatio = longCount / total;
        if (vlRatio < 0.33) {
          wantTier = _LenTier.veryLong;
        } else if (lRatio < 0.33) {
          wantTier = _LenTier.long;
        } else {
          wantTier = _LenTier.medium;
        }
      }

      int targetLen = targetLenForTier(wantTier);
      if (failures > 5) {
        targetLen = max(minAllowedLen, targetLen - (failures - 5));
      }

      _Cand? bestCand;
      List<List<int>>? bestPath;
      _Cand? fallbackCand;
      List<List<int>>? fallbackPath;

      final minAcceptable = failures > 15
          ? minAllowedLen
          : failures > 8
              ? max(minAllowedLen, 3)
              : (occupiedCount >= maskLen * 0.75
                  ? max(minAllowedLen, (targetLen * 0.40).floor())
                  : max(minAllowedLen, (targetLen * 0.60).floor()));

      final checkAll = failures > 15;
      final takeCount = checkAll
          ? candidates.length
          : (levelNumber >= 150 ? 80 : 30);
      final limit = min(takeCount, candidates.length);

      for (int ci = 0; ci < limit; ci++) {
        final cand = candidates[ci];
        pathToken++;
        if (pathToken == 0x7FFFFFFF) {
          pathStamp.fillRange(0, size, 0);
          pathToken = 1;
        }
        final path = _growPath(
          startRow: cand.row,
          startCol: cand.col,
          exitDir: cand.dir,
          maskGrid: maskGrid,
          occupiedGrid: occupiedGrid,
          pathStamp: pathStamp,
          pathToken: pathToken,
          targetLen: targetLen,
          rng: rng,
          rows: rows,
          cols: cols,
          tangleFactor: tangleFactor,
          levelNumber: levelNumber,
          preferBends: preferBends,
          minLen: minAllowedLen,
          allExitPathsGrid: allExitPathsGrid,
          activeUnblockedCount: activeUnblockedCount,
        );

        if (path != null && path.length >= minAcceptable) {
          bestCand = cand;
          bestPath = path;
          break;
        } else if (path != null && path.length >= minAllowedLen) {
          if (fallbackPath == null || path.length > fallbackPath.length) {
            fallbackCand = cand;
            fallbackPath = path;
          }
        }
      }

      final chosenCand = bestCand ?? (failures > 5 ? fallbackCand : null);
      final chosenPath = bestPath ?? (failures > 5 ? fallbackPath : null);

      if (chosenCand != null && chosenPath != null) {
        placeArrow(chosenPath[0][0], chosenPath[0][1], chosenCand.dir, chosenPath);
        candidatesDirty = true;

        if (chosenPath.length >= veryLongMin) {
          veryLongCount++;
        } else if (chosenPath.length >= longMin) {
          longCount++;
        } else {
          medCount++;
        }
        failures = 0;
      } else {
        if (checkAll) break;
        failures++;
      }
    }

    if (occupiedCount < maskLen) {
      occupiedCount += _absorbOrphans(
        reverseArrows,
        occupiedGrid,
        rowMin,
        rowMax,
        colMin,
        colMax,
        maskCells,
        rows,
        cols,
      );
    }

    final arrows = <ArrowModel>[];
    for (int i = reverseArrows.length - 1; i >= 0; i--) {
      final a = reverseArrows[i];
      arrows.add(a.copyWith(id: 'a_${levelNumber}_${arrows.length}'));
    }

    if (arrows.isEmpty) {
      final midR = rows ~/ 2;
      final midC = cols ~/ 2;
      final midC2 = max(0, midC - 1);
      arrows.add(ArrowModel(
        id: 'a_${levelNumber}_0',
        row: midR,
        col: midC,
        direction: ArrowDirection.right,
        path: [
          [midR, midC],
          [midR, midC2]
        ],
      ));
      occupiedGrid[midR * cols + midC] = 1;
      occupiedGrid[midR * cols + midC2] = 1;
      occupiedCount = midC == midC2 ? 1 : 2;
    }

    final emptyIndices = <int>[];
    for (final idx in maskCells) {
      if (occupiedGrid[idx] == 0) {
        emptyIndices.add(idx);
      }
    }
    final emptyCount = emptyIndices.length;
    final orphanDots = <OrphanDot>[];

    if (emptyCount > 0) {
      final orphanGrid = Uint8List(size)..fillRange(0, size, _orphanUnset);
      final ownerGrid = Uint16List(size);
      for (int i = 0; i < arrows.length; i++) {
        for (final pt in arrows[i].path) {
          ownerGrid[pt[0] * cols + pt[1]] = i + 1;
        }
      }
      final activeRedirectors = <int>[];
      final visitStamp = Int32List(size);
      int visitToken = 0;

      double colorProb;
      if (levelNumber == 395 || levelNumber == 437) {
        colorProb = 0.0;
      } else if (type == LevelType.god) {
        if (levelNumber <= 7) {
          colorProb = 0.50;
        } else if (levelNumber <= 20) {
          colorProb = 0.65;
        } else if (levelNumber <= 50) {
          colorProb = 0.78;
        } else {
          colorProb = 0.88;
        }
      } else if (type == LevelType.boss) {
        if (levelNumber <= 7) {
          colorProb = 0.35;
        } else if (levelNumber <= 20) {
          colorProb = 0.50;
        } else if (levelNumber <= 50) {
          colorProb = 0.65;
        } else {
          colorProb = 0.80;
        }
      } else if (levelNumber == 3) {
        colorProb = 0.60;
      } else if (levelNumber <= 14) {
        colorProb = 0.0;
      } else {
        if (levelNumber <= 30) {
          colorProb = 0.10;
        } else if (levelNumber <= 60) {
          colorProb = 0.20;
        } else if (levelNumber <= 150) {
          colorProb = 0.40;
        } else if (levelNumber <= 300) {
          colorProb = 0.65;
        } else {
          colorProb = 0.80;
        }
      }

      final int maxRedirectorsForLevel;
      final int minDistance;
      if (levelNumber >= 500) {
        maxRedirectorsForLevel = (arrows.length * 0.16).round().clamp(12, 48);
        minDistance = 1;
      } else if (levelNumber >= 300) {
        maxRedirectorsForLevel = (arrows.length * 0.14).round().clamp(10, 36);
        minDistance = 2;
      } else if (levelNumber >= 150) {
        maxRedirectorsForLevel = (arrows.length * 0.12).round().clamp(8, 24);
        minDistance = 2;
      } else if (levelNumber <= 30) {
        maxRedirectorsForLevel = 2;
        minDistance = 3;
      } else if (levelNumber <= 100) {
        maxRedirectorsForLevel = 4;
        minDistance = 3;
      } else {
        maxRedirectorsForLevel = 8;
        minDistance = 3;
      }

      bool isRedirectorSetSolvable() {
        if (!allowNonGreedy) {
          return _greedySolveWithGrid(rows, cols, arrows, orphanGrid) != null;
        }
        final activeDots = <OrphanDot>[];
        for (final rIdx in activeRedirectors) {
          activeDots.add(OrphanDot(
            row: rIdx ~/ cols,
            col: rIdx % cols,
            type: OrphanDotType.values[orphanGrid[rIdx]],
          ));
        }
        final tmp = LevelModel(
          levelNumber: levelNumber,
          gridSize: cols,
          rowCount: rows,
          colCount: cols,
          arrows: arrows,
          maskShape: maskShape,
          mask: mask,
          orphanDots: activeDots,
        );
        return LevelSolver.solve(tmp, 250) != null;
      }

      for (int i = 0; i < arrows.length; i++) {
        final arrow = arrows[i];
        ArrowDirection currentDir = arrow.direction;
        final head = arrow.path[0];
        var d = currentDir.delta;
        int nr = head[0] + d[0];
        int nc = head[1] + d[1];
        visitToken++;
        if (visitToken == 0x7FFFFFFF) {
          visitStamp.fillRange(0, size, 0);
          visitToken = 1;
        }

        while (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
          final idx = nr * cols + nc;
          if (visitStamp[idx] == visitToken) break;
          visitStamp[idx] = visitToken;

          if (occupiedGrid[idx] == 0 && maskGrid[idx] == 1) {
            final existing = orphanGrid[idx];
            if (existing == _orphanUnset) {
              final bool shouldColor = rng.nextDouble() < colorProb;
              if (shouldColor && activeRedirectors.length < maxRedirectorsForLevel) {
                bool tooClose = false;
                for (final rIdx in activeRedirectors) {
                  final er = rIdx ~/ cols, ec = rIdx % cols;
                  if ((er - nr).abs() + (ec - nc).abs() < minDistance) {
                    tooClose = true;
                    break;
                  }
                }

                if (!tooClose) {
                  final turns = rng.nextBool()
                      ? [currentDir.turnRight, currentDir.turnLeft]
                      : [currentDir.turnLeft, currentDir.turnRight];

                  bool assigned = false;
                  for (final candDir in turns) {
                    orphanGrid[idx] = _dotTypeForDir(candDir).index;
                    activeRedirectors.add(idx);

                    final isSolvable = _isValidRedirectorGrid(
                          orphanGrid,
                          activeRedirectors,
                          ownerGrid,
                          rows,
                          cols,
                          arrows,
                        ) &&
                        isRedirectorSetSolvable();

                    if (isSolvable) {
                      currentDir = candDir;
                      assigned = true;
                      break;
                    } else {
                      orphanGrid[idx] = _orphanUnset;
                      activeRedirectors.removeLast();
                    }
                  }

                  if (!assigned) {
                    orphanGrid[idx] = _dotTypeForDir(currentDir).index;
                    activeRedirectors.add(idx);
                    final isSolvable = _isValidRedirectorGrid(
                          orphanGrid,
                          activeRedirectors,
                          ownerGrid,
                          rows,
                          cols,
                          arrows,
                        ) &&
                        isRedirectorSetSolvable();
                    if (!isSolvable) {
                      orphanGrid[idx] = _orphanNeutral;
                      activeRedirectors.removeLast();
                    }
                  }
                } else {
                  orphanGrid[idx] = _orphanNeutral;
                }
              } else {
                orphanGrid[idx] = _orphanNeutral;
              }
            } else if (existing < _orphanNeutral) {
              currentDir = ArrowDirection.values[existing];
            }
          }

          d = currentDir.delta;
          nr += d[0];
          nc += d[1];
        }
      }

      for (final idx in emptyIndices) {
        if (orphanGrid[idx] == _orphanUnset) {
          orphanGrid[idx] = _orphanNeutral;
        }
      }

      if (!_isValidRedirectorGrid(
            orphanGrid,
            activeRedirectors,
            ownerGrid,
            rows,
            cols,
            arrows,
          ) ||
          (!allowNonGreedy &&
              _greedySolveWithGrid(rows, cols, arrows, orphanGrid) == null)) {
        for (final idx in emptyIndices) {
          orphanGrid[idx] = _orphanNeutral;
        }
      }

      for (final idx in emptyIndices) {
        orphanDots.add(OrphanDot(
          row: idx ~/ cols,
          col: idx % cols,
          type: OrphanDotType.values[orphanGrid[idx]],
        ));
      }

      final tempLevel = LevelModel(
        levelNumber: levelNumber,
        gridSize: cols,
        rowCount: rows,
        colCount: cols,
        arrows: arrows,
        maskShape: maskShape,
        mask: mask,
        orphanDots: orphanDots,
      );

      if (LevelSolver.solve(tempLevel, 2000) == null) {
        orphanDots.clear();
        for (final idx in emptyIndices) {
          orphanDots.add(OrphanDot(
            row: idx ~/ cols,
            col: idx % cols,
            type: OrphanDotType.neutral,
          ));
        }
      }
    }

    return LevelModel(
      levelNumber: levelNumber,
      gridSize: cols,
      rowCount: rows,
      colCount: cols,
      arrows: arrows,
      maskShape: maskShape,
      mask: mask,
      orphanDots: orphanDots,
    );
  }

  static bool _blocksExitRay(
      int headRow, int headCol, ArrowDirection dir, int r, int c) {
    switch (dir) {
      case ArrowDirection.up:
        return c == headCol && r < headRow;
      case ArrowDirection.down:
        return c == headCol && r > headRow;
      case ArrowDirection.left:
        return r == headRow && c < headCol;
      case ArrowDirection.right:
        return r == headRow && c > headCol;
    }
  }

  static void _shuffleCandidates(
      List<_Cand> candidates, int rows, int cols, Random rng, [int levelNumber = 1]) {
    final centerRow = rows / 2;
    final centerCol = cols / 2;
    final checkZero = levelNumber >= 150;
    for (final c in candidates) {
      if (checkZero) {
        final d = c.dir.delta;
        final nr = c.row + d[0];
        final nc = c.col + d[1];
        c.isZero = nr < 0 || nr >= rows || nc < 0 || nc >= cols;
      } else {
        c.isZero = false;
      }
      c.score = (c.row - centerRow).abs() +
          (c.col - centerCol).abs() +
          (rng.nextDouble() * 2.0 - 1.0);
    }
    candidates.sort((a, b) {
      if (checkZero && a.isZero != b.isZero) {
        return a.isZero ? 1 : -1;
      }
      return a.score.compareTo(b.score);
    });
  }

  static List<_Cand> _exitCandidates(
    List<int> maskCells,
    Uint8List occupiedGrid,
    Int32List rowMin,
    Int32List rowMax,
    Int32List colMin,
    Int32List colMax,
    int rows,
    int cols,
  ) {
    final out = <_Cand>[];
    for (final idx in maskCells) {
      if (occupiedGrid[idx] != 0) continue;
      final r = idx ~/ cols;
      final c = idx % cols;
      if (r < colMin[c]) out.add(_Cand(r, c, ArrowDirection.up));
      if (r > colMax[c]) out.add(_Cand(r, c, ArrowDirection.down));
      if (c < rowMin[r]) out.add(_Cand(r, c, ArrowDirection.left));
      if (c > rowMax[r]) out.add(_Cand(r, c, ArrowDirection.right));
    }
    return out;
  }

  static List<List<int>>? _growPath({
    required int startRow,
    required int startCol,
    required ArrowDirection exitDir,
    required Uint8List maskGrid,
    required Uint8List occupiedGrid,
    required Int32List pathStamp,
    required int pathToken,
    required int targetLen,
    required Random rng,
    required int rows,
    required int cols,
    double tangleFactor = 0.0,
    int levelNumber = 1,
    bool preferBends = false,
    int minLen = 2,
    Uint8List? allExitPathsGrid,
    Uint16List? activeUnblockedCount,
  }) {
    final startIdx = startRow * cols + startCol;
    final path = <List<int>>[
      [startRow, startCol]
    ];
    pathStamp[startIdx] = pathToken;
    int cr = startRow, cc = startCol;
    var growDir = exitDir.opposite;

    for (int step = 1; step < targetLen; step++) {
      final valid = <ArrowDirection>[];
      final curIdx = cr * cols + cc;
      for (final d in ArrowDirection.values) {
        if (d == growDir.opposite) continue;
        final nd = d.delta;
        final nr = cr + nd[0], nc = cc + nd[1];
        if (nr < 0 || nr >= rows || nc < 0 || nc >= cols) continue;
        final nIdx = nr * cols + nc;
        if (maskGrid[nIdx] == 0) continue;
        if (occupiedGrid[nIdx] != 0) continue;
        if (_blocksExitRay(startRow, startCol, exitDir, nr, nc)) continue;
        if (pathStamp[nIdx] == pathToken) continue;

        bool wouldFormLoop = false;
        for (int ni = 0; ni < 4; ni++) {
          final adjR = nr + _nbDr[ni], adjC = nc + _nbDc[ni];
          if (adjR < 0 || adjR >= rows || adjC < 0 || adjC >= cols) continue;
          final adjIdx = adjR * cols + adjC;
          if (adjIdx != curIdx && pathStamp[adjIdx] == pathToken) {
            wouldFormLoop = true;
            break;
          }
        }
        if (wouldFormLoop) continue;

        valid.add(d);
      }
      if (valid.isEmpty) break;

      ArrowDirection chosen;
      if (step == 1) {
        if (!valid.contains(growDir)) break;
        chosen = growDir;
      } else {
        chosen = _packedPick(
          valid,
          cr,
          cc,
          growDir,
          preferBends,
          rows,
          cols,
          maskGrid,
          occupiedGrid,
          rng,
          allExitPathsGrid,
          activeUnblockedCount,
        );
      }

      final nd = chosen.delta;
      cr += nd[0];
      cc += nd[1];
      path.add([cr, cc]);
      pathStamp[cr * cols + cc] = pathToken;
      growDir = chosen;
    }

    return path.length >= minLen ? path : null;
  }

  static ArrowDirection _packedPick(
    List<ArrowDirection> dirs,
    int cr,
    int cc,
    ArrowDirection growDir,
    bool preferBends,
    int rows,
    int cols,
    Uint8List maskGrid,
    Uint8List occupiedGrid,
    Random rng, [
    Uint8List? allExitPathsGrid,
    Uint16List? activeUnblockedCount,
  ]) {
    if (dirs.length == 1) return dirs[0];
    int best = -1;
    final bestDirs = <ArrowDirection>[];
    for (final d in dirs) {
      final nd = d.delta;
      final nr = cr + nd[0], nc = cc + nd[1];
      int score = 0;
      int occNb = 0;
      int emptyNb = 0;
      for (int ni = 0; ni < 4; ni++) {
        final ar = nr + _nbDr[ni], ac = nc + _nbDc[ni];
        if (ar < 0 || ar >= rows || ac < 0 || ac >= cols) {
          occNb++;
        } else {
          final aIdx = ar * cols + ac;
          if (maskGrid[aIdx] == 0 || occupiedGrid[aIdx] != 0) {
            occNb++;
          } else {
            emptyNb++;
          }
        }
      }
      score += occNb * 10;
      if (emptyNb == 1) score += 15;
      if (preferBends && d != growDir) score += 6;
      final nIdx = nr * cols + nc;
      if (activeUnblockedCount != null && activeUnblockedCount[nIdx] > 0) {
        score += 4;
      }
      if (allExitPathsGrid != null && allExitPathsGrid[nIdx] != 0) {
        score += 2;
      }
      if (score > best) {
        best = score;
        bestDirs.clear();
        bestDirs.add(d);
      } else if (score == best) {
        bestDirs.add(d);
      }
    }
    return bestDirs[rng.nextInt(bestDirs.length)];
  }

  static OrphanDotType _dotTypeForDir(ArrowDirection dir) {
    switch (dir) {
      case ArrowDirection.up:
        return OrphanDotType.up;
      case ArrowDirection.down:
        return OrphanDotType.down;
      case ArrowDirection.left:
        return OrphanDotType.left;
      case ArrowDirection.right:
        return OrphanDotType.right;
    }
  }

  static bool _hasRedirectorCycle(
    Uint8List orphanGrid,
    List<int> activeRedirectors,
    int rows,
    int cols,
    Int32List visitStamp,
  ) {
    final maxSteps = rows * cols;
    final size = maxSteps;
    int token = 0;
    for (final startIdx in activeRedirectors) {
      token++;
      if (token == 0x7FFFFFFF) {
        visitStamp.fillRange(0, size, 0);
        token = 1;
      }
      int r = startIdx ~/ cols;
      int c = startIdx % cols;
      ArrowDirection dir = ArrowDirection.values[orphanGrid[startIdx]];
      visitStamp[startIdx] = token;
      int steps = 0;

      while (true) {
        final d = dir.delta;
        r += d[0];
        c += d[1];
        if (r < 0 || r >= rows || c < 0 || c >= cols) break;
        steps++;
        if (steps > maxSteps) return true;

        final idx = r * cols + c;
        final nextType = orphanGrid[idx];
        if (nextType < _orphanNeutral) {
          if (visitStamp[idx] == token) return true;
          visitStamp[idx] = token;
          dir = ArrowDirection.values[nextType];
        }
      }
    }
    return false;
  }

  static bool _isValidRedirectorGrid(
    Uint8List orphanGrid,
    List<int> activeRedirectors,
    Uint16List ownerGrid,
    int rows,
    int cols,
    List<ArrowModel> arrows,
  ) {
    final size = rows * cols;
    final visitStamp = Int32List(size);
    if (_hasRedirectorCycle(orphanGrid, activeRedirectors, rows, cols, visitStamp)) {
      return false;
    }
    int token = 0;
    visitStamp.fillRange(0, size, 0);
    for (int i = 0; i < arrows.length; i++) {
      final arrow = arrows[i];
      ArrowDirection currentDir = arrow.direction;
      final head = arrow.path[0];
      final headIdx = head[0] * cols + head[1];
      var d = currentDir.delta;
      int nr = head[0] + d[0];
      int nc = head[1] + d[1];
      token++;
      if (token == 0x7FFFFFFF) {
        visitStamp.fillRange(0, size, 0);
        token = 1;
      }
      final arrowTag = i + 1;
      while (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
        final idx = nr * cols + nc;
        if (visitStamp[idx] == token) return false;
        visitStamp[idx] = token;
        if (ownerGrid[idx] == arrowTag && idx != headIdx) return false;
        final dotType = orphanGrid[idx];
        if (dotType < _orphanNeutral) {
          currentDir = ArrowDirection.values[dotType];
        }
        d = currentDir.delta;
        nr += d[0];
        nc += d[1];
      }
    }
    return true;
  }

  static _Params _paramsFor(
      int level, LevelType type, int cols, int rows, Set<String> mask) {
    int avgLen;
    int arrowCount;

    if (level <= 3) {
      avgLen = 2;
      arrowCount = 4;
      return _Params(arrowCount, avgLen, mask.length);
    }

    final int cyclePhase = (level - 1) % 5;
    final bool isFlowLevel = cyclePhase == 4;

    if (level == 395 || level == 437) {
      avgLen = 6;
    } else if (isFlowLevel) {
      avgLen = (cols > 20 || rows > 20) ? 4 : 3;
    } else if (level <= 15) {
      avgLen = 3;
    } else if (level <= 50) {
      avgLen = 4;
    } else if (level < 150) {
      avgLen = 5;
    } else if (level < 300) {
      avgLen = 7;
    } else if (level < 500) {
      avgLen = 8;
    } else {
      avgLen = 9;
    }

    final totalCells = mask.length;
    final double fillRate = (level >= 150) ? 1.0 : (isFlowLevel ? 0.88 : 1.0);
    final targetOccupiedCells = (totalCells * fillRate).round();
    arrowCount = (targetOccupiedCells / avgLen).round().clamp(4, 1200);

    return _Params(arrowCount, avgLen, targetOccupiedCells);
  }

  static MaskShape _shapeFor(LevelType type, Random rng) {
    switch (type) {
      case LevelType.normal:
        return MaskShape.square;
      case LevelType.boss:
        const bossShapes = [
          MaskShape.cat,
          MaskShape.dog,
          MaskShape.frog,
          MaskShape.fox,
          MaskShape.tiger,
          MaskShape.panda,
          MaskShape.fish,
          MaskShape.bird,
          MaskShape.butterfly,
          MaskShape.guitar,
          MaskShape.tree,
          MaskShape.house,
          MaskShape.crown,
          MaskShape.rocket,
          MaskShape.ghost,
          MaskShape.skull,
          MaskShape.mushroom,
          MaskShape.cactus,
          MaskShape.sword,
          MaskShape.anchor,
          MaskShape.umbrella,
        ];
        return bossShapes[rng.nextInt(bossShapes.length)];
      case LevelType.god:
        const godShapes = [
          MaskShape.heart,
          MaskShape.star,
          MaskShape.diamond,
          MaskShape.hexagon,
          MaskShape.blob,
          MaskShape.circle,
          MaskShape.crescent,
          MaskShape.clover,
          MaskShape.bolt,
          MaskShape.shield,
          MaskShape.spade,
          MaskShape.club,
          MaskShape.plus,
        ];
        return godShapes[rng.nextInt(godShapes.length)];
    }
  }

  static int _absorbOrphans(
    List<ArrowModel> arrows,
    Uint8List occupiedGrid,
    Int32List rowMin,
    Int32List rowMax,
    Int32List colMin,
    Int32List colMax,
    List<int> maskCells,
    int rows,
    int cols,
  ) {
    int absorbed = 0;
    bool madeProgress = true;
    while (madeProgress) {
      madeProgress = false;
      for (final idx in maskCells) {
        if (occupiedGrid[idx] != 0) continue;
        final r = idx ~/ cols;
        final c = idx % cols;

        for (int i = 0; i < arrows.length; i++) {
          final arrow = arrows[i];
          final tail = arrow.path.last;
          final head = arrow.path.first;
          final distTail = (tail[0] - r).abs() + (tail[1] - c).abs();
          final d = arrow.direction.delta;
          final isHeadFront = (head[0] + d[0] == r) && (head[1] + d[1] == c);

          if (distTail == 1) {
            if (_blocksExitRay(head[0], head[1], arrow.direction, r, c)) {
              continue;
            }

            bool blocksOther = false;
            for (int j = i + 1; j < arrows.length; j++) {
              final oh = arrows[j].path[0];
              if (_blocksExitRay(oh[0], oh[1], arrows[j].direction, r, c)) {
                blocksOther = true;
                break;
              }
            }
            if (blocksOther) continue;

            bool wouldFormLoop = false;
            if (arrow.path.length >= 3) {
              for (int ni = 0; ni < 4; ni++) {
                final adjR = r + _nbDr[ni], adjC = c + _nbDc[ni];
                if (adjR == tail[0] && adjC == tail[1]) continue;
                for (final pt in arrow.path) {
                  if (pt[0] == adjR && pt[1] == adjC) {
                    wouldFormLoop = true;
                    break;
                  }
                }
                if (wouldFormLoop) break;
              }
            }
            if (wouldFormLoop) continue;

            final newPath = List<List<int>>.from(arrow.path)..add([r, c]);
            arrows[i] = arrow.copyWith(path: newPath);
            occupiedGrid[idx] = 1;
            if (c < rowMin[r]) rowMin[r] = c;
            if (c > rowMax[r]) rowMax[r] = c;
            if (r < colMin[c]) colMin[c] = r;
            if (r > colMax[c]) colMax[c] = r;
            absorbed++;
            madeProgress = true;
            break;
          } else if (isHeadFront) {
            bool blocksOther = false;
            for (int j = i + 1; j < arrows.length; j++) {
              final oh = arrows[j].path[0];
              if (_blocksExitRay(oh[0], oh[1], arrows[j].direction, r, c)) {
                blocksOther = true;
                break;
              }
            }
            if (blocksOther) continue;

            final newPath = <List<int>>[[r, c], ...arrow.path];
            arrows[i] = arrow.copyWith(path: newPath, row: r, col: c);
            occupiedGrid[idx] = 1;
            if (c < rowMin[r]) rowMin[r] = c;
            if (c > rowMax[r]) rowMax[r] = c;
            if (r < colMin[c]) colMin[c] = r;
            if (r > colMax[c]) colMax[c] = r;
            absorbed++;
            madeProgress = true;
            break;
          }
        }
      }
    }
    return absorbed;
  }

  static List<String>? _greedySolveWithGrid(
    int rows,
    int cols,
    List<ArrowModel> arrows,
    Uint8List orphanGrid,
  ) {
    final size = rows * cols;
    final board = Uint16List(size);
    for (int i = 0; i < arrows.length; i++) {
      for (final pt in arrows[i].path) {
        board[pt[0] * cols + pt[1]] = i + 1;
      }
    }

    final orphanActive = Uint8List(size);
    for (int idx = 0; idx < size; idx++) {
      if (orphanGrid[idx] != _orphanUnset) {
        orphanActive[idx] = 1;
      }
    }

    final active = Uint8List(arrows.length)..fillRange(0, arrows.length, 1);
    final order = <String>[];
    int remaining = arrows.length;

    final exitVisited = Uint32List(size);
    int exitToken = 0;

    List<int>? tryExit(int ai) {
      exitToken++;
      if (exitToken == 0) {
        exitVisited.fillRange(0, size, 0);
        exitToken = 1;
      }
      ArrowDirection dir = arrows[ai].direction;
      final h = arrows[ai].path[0];
      var d = dir.delta;
      int nr = h[0] + d[0], nc = h[1] + d[1];
      final consumed = <int>[];
      while (nr >= 0 && nr < rows && nc >= 0 && nc < cols) {
        final idx = nr * cols + nc;
        if (exitVisited[idx] == exitToken) return null;
        exitVisited[idx] = exitToken;
        if (orphanActive[idx] != 0) {
          consumed.add(idx);
          final t = orphanGrid[idx];
          if (t < _orphanNeutral) {
            dir = ArrowDirection.values[t];
          }
        } else {
          final val = board[idx];
          if (val != 0 && val != ai + 1) {
            return null;
          }
        }
        d = dir.delta;
        nr += d[0];
        nc += d[1];
      }
      return consumed;
    }

    void clearArrow(int idx) {
      active[idx] = 0;
      remaining--;
      for (final pt in arrows[idx].path) {
        board[pt[0] * cols + pt[1]] = 0;
      }
      order.add(arrows[idx].id);
    }

    bool madeProgress = true;
    while (madeProgress && remaining > 0) {
      madeProgress = false;

      for (int i = 0; i < arrows.length; i++) {
        if (active[i] == 0) continue;
        final c = tryExit(i);
        if (c != null) {
          for (final f in c) {
            orphanActive[f] = 0;
          }
          clearArrow(i);
          madeProgress = true;
        }
      }
    }

    return remaining == 0 ? order : null;
  }

  static List<String>? greedySolve(LevelModel level) {
    final rows = level.rows;
    final cols = level.cols;
    final orphanGrid = Uint8List(rows * cols)..fillRange(0, rows * cols, _orphanUnset);
    for (final od in level.orphanDots) {
      orphanGrid[od.row * cols + od.col] = od.type.index;
    }
    return _greedySolveWithGrid(rows, cols, level.arrows, orphanGrid);
  }
}

enum _LenTier { veryLong, long, medium }

class _ActiveRay {
  final int row, col;
  final ArrowDirection dir;
  _ActiveRay(this.row, this.col, this.dir);
}

class _Cand {
  final int row, col;
  final ArrowDirection dir;
  bool isZero = false;
  double score = 0;
  _Cand(this.row, this.col, this.dir);
}

class _Params {
  final int arrowCount, avgLen, targetCells;
  _Params(this.arrowCount, this.avgLen, this.targetCells);
}
