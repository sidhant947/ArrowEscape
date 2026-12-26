import 'dart:math';

class MaskGenerator {
  MaskGenerator._();

  static Set<String> shapeByName(String name, int side, Random rng) {
    switch (name) {
      case 'cat':       return catMask(side);
      case 'dog':       return dogMask(side);
      case 'frog':      return frogMask(side);
      case 'fox':       return foxMask(side);
      case 'tiger':     return tigerMask(side);
      case 'panda':     return pandaMask(side);
      case 'fish':      return fishMask(side);
      case 'bird':      return birdMask(side);
      case 'butterfly': return butterflyMask(side);
      case 'guitar':    return guitarMask(side);
      case 'tree':      return treeMask(side);
      case 'house':     return houseMask(side);
      case 'crown':     return crownMask(side);
      case 'heart':     return heartMask(side);
      case 'star':      return starMask(side, 5);
      case 'diamond':   return diamondMask(side);
      case 'hexagon':   return hexagonMask(side);
      case 'blob':      return blobMask(side, rng.nextInt(9999));
      case 'circle':    return circleMask(side);
      case 'crescent':  return crescentMask(side);
      case 'clover':    return cloverMask(side);
      case 'bolt':      return boltMask(side);
      case 'shield':    return shieldMask(side);
      case 'spade':     return spadeMask(side);
      case 'club':      return clubMask(side);
      case 'plus':      return plusMask(side);
      case 'rocket':    return rocketMask(side);
      case 'ghost':     return ghostMask(side);
      case 'skull':     return skullMask(side);
      case 'mushroom':  return mushroomMask(side);
      case 'cactus':    return cactusMask(side);
      case 'sword':     return swordMask(side);
      case 'anchor':    return anchorMask(side);
      case 'umbrella':  return umbrellaMask(side);
      default:          return squareMask(side);
    }
  }

  static bool _inCircle(double x, double y, double cx, double cy, double r) {
    final dx = x - cx;
    final dy = y - cy;
    return dx * dx + dy * dy <= r * r;
  }

  static bool _inEllipse(
      double x, double y, double cx, double cy, double rx, double ry) {
    final dx = (x - cx) / rx;
    final dy = (y - cy) / ry;
    return dx * dx + dy * dy <= 1.0;
  }

  static bool _inBox(
      double x, double y, double x0, double x1, double y0, double y1) {
    return x >= x0 && x <= x1 && y >= y0 && y <= y1;
  }

  static bool _inSeg(double x, double y, double x1, double y1, double x2,
      double y2, double r) {
    final vx = x2 - x1;
    final vy = y2 - y1;
    final lenSq = vx * vx + vy * vy;
    final t = lenSq == 0
        ? 0.0
        : (((x - x1) * vx + (y - y1) * vy) / lenSq).clamp(0.0, 1.0);
    final px = x1 + t * vx;
    final py = y1 + t * vy;
    final dx = x - px;
    final dy = y - py;
    return dx * dx + dy * dy <= r * r;
  }

  static double _edgeSign(
      double px, double py, double x1, double y1, double x2, double y2) {
    return (px - x2) * (y1 - y2) - (x1 - x2) * (py - y2);
  }

  static bool _inTri(double x, double y, double x1, double y1, double x2,
      double y2, double x3, double y3) {
    final d1 = _edgeSign(x, y, x1, y1, x2, y2);
    final d2 = _edgeSign(x, y, x2, y2, x3, y3);
    final d3 = _edgeSign(x, y, x3, y3, x1, y1);
    final hasNeg = d1 < 0 || d2 < 0 || d3 < 0;
    final hasPos = d1 > 0 || d2 > 0 || d3 > 0;
    return !(hasNeg && hasPos);
  }

  static Set<String> _fromPredicate(
      int side, bool Function(double x, double y, double absDx) predicate) {
    final mask = <String>{};
    final s = side.toDouble();
    final half = s * 0.5;
    for (int r = 0; r < side; r++) {
      final y = (r + 0.5) / s;
      for (int c = 0; c < side; c++) {
        final x = (c + 0.5) / s;
        final mc = c <= side - 1 - c ? c : side - 1 - c;
        final absDx = (half - (mc + 0.5)).abs() / s;
        if (predicate(x, y, absDx)) {
          mask.add('$r,$c');
        }
      }
    }
    return _clean(mask, side);
  }

  static Set<String> _clean(Set<String> mask, int side) {
    if (mask.isEmpty) return mask;
    final visited = <String>{};
    final regions = <Set<String>>[];
    for (final cell in mask) {
      if (visited.contains(cell)) continue;
      final region = <String>{};
      final stack = [cell];
      while (stack.isNotEmpty) {
        final cur = stack.removeLast();
        if (!mask.contains(cur) || visited.contains(cur)) continue;
        visited.add(cur);
        region.add(cur);
        final comma = cur.indexOf(',');
        final r = int.parse(cur.substring(0, comma));
        final c = int.parse(cur.substring(comma + 1));
        for (final d in const [[-1, 0], [1, 0], [0, -1], [0, 1]]) {
          final nk = '${r + d[0]},${c + d[1]}';
          if (mask.contains(nk) && !visited.contains(nk)) stack.add(nk);
        }
      }
      if (region.isNotEmpty) regions.add(region);
    }
    if (regions.isEmpty) return mask;
    regions.sort((a, b) => b.length.compareTo(a.length));
    return regions.first;
  }

  static Set<String> rectMask(int cols, int rows) {
    final mask = <String>{};
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        mask.add('$r,$c');
      }
    }
    return mask;
  }

  static Set<String> squareMask(int side) => rectMask(side, side);

  static Set<String> circleMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      return _inCircle(x, y, 0.5, 0.5, 0.45);
    });
  }

  static Set<String> diamondMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      return absDx / 0.45 + (y - 0.5).abs() / 0.46 <= 1.0;
    });
  }

  static Set<String> hexagonMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      final dy = (y - 0.5).abs();
      return dy <= 0.43 && absDx * 0.866 + dy * 0.5 <= 0.43 && absDx <= 0.45;
    });
  }

  static Set<String> starMask(int side, int points) {
    const cx = 0.5;
    const cy = 0.52;
    const outerR = 0.46;
    const innerR = 0.21;
    final step = pi / points;
    final ox = List<double>.generate(points, (i) => cx + outerR * cos(-pi / 2 + i * 2 * step));
    final oy = List<double>.generate(points, (i) => cy + outerR * sin(-pi / 2 + i * 2 * step));
    final ix = List<double>.generate(points, (i) => cx + innerR * cos(-pi / 2 + (i * 2 + 1) * step));
    final iy = List<double>.generate(points, (i) => cy + innerR * sin(-pi / 2 + (i * 2 + 1) * step));
    return _fromPredicate(side, (x, y, absDx) {
      final sx = 0.5 - absDx;
      for (int i = 0; i < points; i++) {
        final prev = (i + points - 1) % points;
        if (_inTri(sx, y, cx, cy, ix[i], iy[i], ix[prev], iy[prev])) {
          return true;
        }
        if (_inTri(sx, y, ox[i], oy[i], ix[i], iy[i], ix[prev], iy[prev])) {
          return true;
        }
      }
      return false;
    });
  }

  static Set<String> heartMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      final cx = absDx / 0.44;
      final cy = (0.50 - y) / 0.42;
      final a = cx * cx + cy * cy - 0.82;
      if (a * a * a - cx * cx * cy * cy * cy <= 0) return true;
      if (_inEllipse(absDx, y, 0.22, 0.34, 0.22, 0.20)) return true;
      return _inTri(absDx, y, 0.0, 0.40, 0.40, 0.40, 0.0, 0.90);
    });
  }

  static Set<String> blobMask(int side, int seed) {
    final rng = Random(seed);
    final offsets = List.generate(6, (i) {
      final angle = (i / 6.0) * 2 * pi;
      final dist = 0.16 + rng.nextDouble() * 0.12;
      final r = 0.15 + rng.nextDouble() * 0.08;
      return [0.5 + cos(angle) * dist, 0.5 + sin(angle) * dist, r];
    });
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(x, y, 0.5, 0.5, 0.28, 0.28)) return true;
      for (final o in offsets) {
        if (_inCircle(x, y, o[0], o[1], o[2])) return true;
      }
      return false;
    });
  }

  static Set<String> crescentMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      return _inCircle(x, y, 0.52, 0.50, 0.43) &&
          !_inCircle(x, y, 0.33, 0.45, 0.34);
    });
  }

  static Set<String> cloverMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inCircle(absDx, y, 0.17, 0.30, 0.19)) return true;
      if (_inCircle(absDx, y, 0.20, 0.62, 0.19)) return true;
      if (_inCircle(absDx, y, 0.0, 0.46, 0.16)) return true;
      if (_inSeg(absDx, y, 0.0, 0.56, 0.0, 0.91, 0.055)) return true;
      return false;
    });
  }

  static Set<String> boltMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inTri(x, y, 0.72, 0.06, 0.16, 0.56, 0.58, 0.56)) return true;
      if (_inTri(x, y, 0.28, 0.94, 0.84, 0.42, 0.42, 0.42)) return true;
      return false;
    });
  }

  static Set<String> shieldMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inBox(absDx, y, 0.0, 0.40, 0.12, 0.50)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.14, 0.40, 0.06)) return true;
      if (y >= 0.48 && y <= 0.92) {
        final t = (y - 0.48) / 0.44;
        if (absDx <= 0.40 * pow(1.0 - t, 0.72)) return true;
      }
      return false;
    });
  }

  static Set<String> spadeMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inTri(absDx, y, 0.0, 0.08, 0.39, 0.48, 0.0, 0.52)) return true;
      if (_inCircle(absDx, y, 0.20, 0.56, 0.20)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.46, 0.22, 0.22)) return true;
      if (_inTri(absDx, y, 0.0, 0.56, 0.08, 0.64, 0.20, 0.92)) return true;
      if (_inBox(absDx, y, 0.0, 0.075, 0.62, 0.92)) return true;
      return false;
    });
  }

  static Set<String> clubMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inCircle(absDx, y, 0.0, 0.27, 0.20)) return true;
      if (_inCircle(absDx, y, 0.23, 0.54, 0.20)) return true;
      if (_inCircle(absDx, y, 0.0, 0.48, 0.13)) return true;
      if (_inTri(absDx, y, 0.0, 0.56, 0.075, 0.66, 0.19, 0.92)) return true;
      if (_inBox(absDx, y, 0.0, 0.075, 0.56, 0.92)) return true;
      return false;
    });
  }

  static Set<String> plusMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      final absDy = (y - 0.5).abs();
      return (absDx <= 0.18 && absDy <= 0.44) ||
          (absDy <= 0.18 && absDx <= 0.44);
    });
  }

  static Set<String> catMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.58, 0.34, 0.30)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.68, 0.24, 0.22)) return true;
      if (_inTri(absDx, y, 0.34, 0.09, 0.10, 0.38, 0.39, 0.48)) return true;
      if (_inEllipse(absDx, y, 0.26, 0.60, 0.14, 0.15)) return true;
      return false;
    });
  }

  static Set<String> dogMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.40, 0.26, 0.27)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.66, 0.19, 0.24)) return true;
      if (_inEllipse(absDx, y, 0.30, 0.54, 0.12, 0.30)) return true;
      if (_inTri(absDx, y, 0.14, 0.18, 0.36, 0.26, 0.38, 0.52)) return true;
      return false;
    });
  }

  static Set<String> frogMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.59, 0.43, 0.28)) return true;
      if (_inCircle(absDx, y, 0.23, 0.27, 0.16)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.40, 0.22, 0.14)) return true;
      if (_inEllipse(absDx, y, 0.26, 0.80, 0.17, 0.10)) return true;
      return false;
    });
  }

  static Set<String> foxMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inTri(absDx, y, 0.36, 0.06, 0.10, 0.38, 0.38, 0.48)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.46, 0.28, 0.21)) return true;
      if (_inTri(absDx, y, 0.45, 0.50, 0.0, 0.34, 0.0, 0.72)) return true;
      if (_inTri(absDx, y, 0.0, 0.46, 0.40, 0.52, 0.0, 0.94)) return true;
      return false;
    });
  }

  static Set<String> tigerMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.53, 0.36, 0.33)) return true;
      if (_inCircle(absDx, y, 0.30, 0.23, 0.13)) return true;
      if (_inTri(absDx, y, 0.45, 0.54, 0.24, 0.42, 0.28, 0.66)) return true;
      if (_inTri(absDx, y, 0.44, 0.68, 0.20, 0.56, 0.18, 0.78)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.76, 0.22, 0.13)) return true;
      return false;
    });
  }

  static Set<String> pandaMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.56, 0.39, 0.34)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.64, 0.35, 0.27)) return true;
      if (_inCircle(absDx, y, 0.30, 0.22, 0.155)) return true;
      return false;
    });
  }

  static Set<String> fishMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(x, y, 0.39, 0.50, 0.31, 0.25)) return true;
      if (_inTri(x, y, 0.34, 0.15, 0.24, 0.32, 0.58, 0.34)) return true;
      if (_inTri(x, y, 0.42, 0.82, 0.30, 0.66, 0.55, 0.66)) return true;
      if (_inTri(x, y, 0.58, 0.50, 0.91, 0.19, 0.91, 0.81) &&
          !_inTri(x, y, 0.80, 0.50, 0.96, 0.30, 0.96, 0.70)) {
        return true;
      }
      return false;
    });
  }

  static Set<String> birdMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.46, 0.15, 0.24)) return true;
      if (_inCircle(absDx, y, 0.0, 0.20, 0.11)) return true;
      if (_inTri(absDx, y, 0.0, 0.07, 0.06, 0.17, 0.0, 0.17)) return true;
      if (_inTri(absDx, y, 0.09, 0.38, 0.46, 0.26, 0.34, 0.58)) return true;
      if (_inTri(absDx, y, 0.08, 0.40, 0.36, 0.56, 0.10, 0.64)) return true;
      if (_inTri(absDx, y, 0.0, 0.60, 0.17, 0.91, 0.0, 0.91)) return true;
      return false;
    });
  }

  static Set<String> butterflyMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.53, 0.09, 0.34)) return true;
      if (_inSeg(absDx, y, 0.02, 0.24, 0.14, 0.11, 0.045)) return true;
      if (_inEllipse(absDx, y, 0.25, 0.36, 0.22, 0.20)) return true;
      if (_inEllipse(absDx, y, 0.21, 0.68, 0.18, 0.19)) return true;
      if (_inBox(absDx, y, 0.0, 0.18, 0.36, 0.72)) return true;
      return false;
    });
  }

  static Set<String> guitarMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.74, 0.31, 0.20)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.49, 0.22, 0.15)) return true;
      if (_inBox(absDx, y, 0.0, 0.16, 0.48, 0.74)) return true;
      if (_inBox(absDx, y, 0.0, 0.075, 0.16, 0.48)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.11, 0.125, 0.075)) return true;
      return false;
    });
  }

  static Set<String> treeMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inTri(absDx, y, 0.0, 0.07, 0.26, 0.36, 0.0, 0.36)) return true;
      if (_inTri(absDx, y, 0.0, 0.26, 0.35, 0.56, 0.0, 0.56)) return true;
      if (_inTri(absDx, y, 0.0, 0.44, 0.43, 0.75, 0.0, 0.75)) return true;
      if (_inBox(absDx, y, 0.0, 0.11, 0.72, 0.93)) return true;
      return false;
    });
  }

  static Set<String> houseMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inTri(absDx, y, 0.0, 0.08, 0.45, 0.46, 0.0, 0.46)) return true;
      if (_inBox(absDx, y, 0.0, 0.36, 0.44, 0.92)) return true;
      if (_inBox(x, y, 0.64, 0.78, 0.14, 0.44)) return true;
      return false;
    });
  }

  static Set<String> crownMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inBox(absDx, y, 0.0, 0.40, 0.60, 0.86)) return true;
      if (_inBox(absDx, y, 0.0, 0.42, 0.74, 0.86)) return true;
      if (_inTri(absDx, y, 0.0, 0.14, 0.21, 0.62, 0.0, 0.62)) return true;
      if (_inTri(absDx, y, 0.40, 0.24, 0.16, 0.62, 0.40, 0.62)) return true;
      if (_inCircle(absDx, y, 0.0, 0.15, 0.065)) return true;
      if (_inCircle(absDx, y, 0.38, 0.26, 0.065)) return true;
      return false;
    });
  }

  static Set<String> rocketMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inTri(absDx, y, 0.0, 0.06, 0.23, 0.36, 0.0, 0.36)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.49, 0.23, 0.33)) return true;
      if (_inTri(absDx, y, 0.15, 0.48, 0.44, 0.82, 0.15, 0.78)) return true;
      if (_inTri(absDx, y, 0.0, 0.95, 0.16, 0.74, 0.0, 0.74)) return true;
      return false;
    });
  }

  static Set<String> ghostMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.42, 0.36, 0.33)) return true;
      if (_inBox(absDx, y, 0.0, 0.36, 0.42, 0.68)) return true;
      if (_inCircle(absDx, y, 0.26, 0.77, 0.10)) return true;
      if (_inCircle(absDx, y, 0.0, 0.77, 0.105)) return true;
      if (_inBox(absDx, y, 0.20, 0.36, 0.66, 0.77)) return true;
      if (_inBox(absDx, y, 0.0, 0.105, 0.66, 0.77)) return true;
      return false;
    });
  }

  static Set<String> skullMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.40, 0.37, 0.32)) return true;
      if (_inBox(absDx, y, 0.0, 0.22, 0.62, 0.90)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.82, 0.22, 0.10)) return true;
      return false;
    });
  }

  static Set<String> mushroomMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.46, 0.43, 0.34) && y <= 0.52) return true;
      if (_inBox(absDx, y, 0.0, 0.43, 0.48, 0.56)) return true;
      if (_inBox(absDx, y, 0.0, 0.18, 0.54, 0.88)) return true;
      if (_inEllipse(absDx, y, 0.0, 0.86, 0.20, 0.08)) return true;
      return false;
    });
  }

  static Set<String> cactusMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inSeg(x, y, 0.50, 0.16, 0.50, 0.90, 0.11)) return true;
      if (_inSeg(x, y, 0.50, 0.56, 0.22, 0.56, 0.08)) return true;
      if (_inSeg(x, y, 0.22, 0.56, 0.22, 0.30, 0.085)) return true;
      if (_inSeg(x, y, 0.50, 0.46, 0.78, 0.46, 0.08)) return true;
      if (_inSeg(x, y, 0.78, 0.46, 0.78, 0.24, 0.085)) return true;
      return false;
    });
  }

  static Set<String> swordMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inTri(absDx, y, 0.0, 0.05, 0.14, 0.24, 0.0, 0.24)) return true;
      if (_inBox(absDx, y, 0.0, 0.135, 0.22, 0.62)) return true;
      if (_inBox(absDx, y, 0.0, 0.38, 0.57, 0.69)) return true;
      if (_inBox(absDx, y, 0.0, 0.095, 0.68, 0.87)) return true;
      if (_inCircle(absDx, y, 0.0, 0.86, 0.115)) return true;
      return false;
    });
  }

  static Set<String> anchorMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inCircle(absDx, y, 0.0, 0.17, 0.105)) return true;
      if (_inBox(absDx, y, 0.0, 0.075, 0.22, 0.84)) return true;
      if (_inBox(absDx, y, 0.0, 0.28, 0.31, 0.40)) return true;
      if (_inSeg(absDx, y, 0.0, 0.85, 0.24, 0.80, 0.065)) return true;
      if (_inSeg(absDx, y, 0.24, 0.80, 0.37, 0.62, 0.065)) return true;
      if (_inTri(absDx, y, 0.41, 0.56, 0.26, 0.60, 0.42, 0.72)) return true;
      return false;
    });
  }

  static Set<String> umbrellaMask(int side) {
    return _fromPredicate(side, (x, y, absDx) {
      if (_inEllipse(absDx, y, 0.0, 0.46, 0.44, 0.36) && y <= 0.48) return true;
      if (_inCircle(absDx, y, 0.0, 0.12, 0.055)) return true;
      if (_inSeg(x, y, 0.50, 0.44, 0.50, 0.82, 0.06)) return true;
      if (_inSeg(x, y, 0.50, 0.82, 0.40, 0.89, 0.06)) return true;
      if (_inSeg(x, y, 0.40, 0.89, 0.31, 0.80, 0.06)) return true;
      return false;
    });
  }
}
