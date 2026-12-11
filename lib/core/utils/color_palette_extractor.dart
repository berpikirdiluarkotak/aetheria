import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import '../models/track.dart';

/// Extracts a 4-color Liquid Glass palette from album artwork bytes off the UI thread.
class ColorPaletteExtractor {
  ColorPaletteExtractor._();

  static Future<TrackPalette> extractFromBytes(Uint8List imageBytes) async {
    try {
      return await compute(_extractSync, imageBytes);
    } catch (_) {
      return TrackPalette.defaultDark;
    }
  }

  static TrackPalette _extractSync(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return TrackPalette.defaultDark;

    // Downsample to 28x28 for fast <10ms quantized clustering
    final small = img.copyResize(decoded, width: 28, height: 28);
    final samples = <List<double>>[];

    for (int y = 0; y < small.height; y++) {
      for (int x = 0; x < small.width; x++) {
        final px = small.getPixel(x, y);
        final r = px.r.toDouble();
        final g = px.g.toDouble();
        final b = px.b.toDouble();
        final luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        // Skip near-pure black/white noise if possible, keeping rich tonal pixels
        if (luma > 12 && luma < 245) {
          samples.add([r, g, b]);
        }
      }
    }

    if (samples.length < 4) {
      return TrackPalette.defaultDark;
    }

    // Deterministic 4-centroid K-Means initialization (spread across quartiles)
    final centroids = <List<double>>[
      List<double>.from(samples[0]),
      List<double>.from(samples[samples.length ~/ 3]),
      List<double>.from(samples[(samples.length * 2) ~/ 3]),
      List<double>.from(samples[samples.length - 1]),
    ];

    final counts = List<int>.filled(4, 0);
    for (int iter = 0; iter < 6; iter++) {
      final sums = List.generate(4, (_) => [0.0, 0.0, 0.0]);
      counts.fillRange(0, 4, 0);

      for (final s in samples) {
        int bestIdx = 0;
        double bestDist = double.infinity;
        for (int c = 0; c < 4; c++) {
          final dr = s[0] - centroids[c][0];
          final dg = s[1] - centroids[c][1];
          final db = s[2] - centroids[c][2];
          final d = dr * dr + dg * dg + db * db;
          if (d < bestDist) {
            bestDist = d;
            bestIdx = c;
          }
        }
        sums[bestIdx][0] += s[0];
        sums[bestIdx][1] += s[1];
        sums[bestIdx][2] += s[2];
        counts[bestIdx]++;
      }

      for (int c = 0; c < 4; c++) {
        if (counts[c] > 0) {
          centroids[c][0] = sums[c][0] / counts[c];
          centroids[c][1] = sums[c][1] / counts[c];
          centroids[c][2] = sums[c][2] / counts[c];
        }
      }
    }

    // Score clusters by saturation * population so vibrant colors lead
    final ranked = List.generate(4, (i) {
      final r = centroids[i][0] / 255.0;
      final g = centroids[i][1] / 255.0;
      final b = centroids[i][2] / 255.0;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final sat = maxC == 0 ? 0.0 : (maxC - minC) / maxC;
      final luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      return (
        rgb: centroids[i],
        count: counts[i],
        sat: sat,
        luma: luma,
        score: (sat * 1.8 + 0.25) * math.sqrt(counts[i].toDouble() + 1.0),
      );
    });

    ranked.sort((a, b) => b.score.compareTo(a.score));

    int toArgb(List<double> rgb, {double darken = 1.0, double boostSat = 1.0}) {
      var r = (rgb[0] / 255.0).clamp(0.0, 1.0);
      var g = (rgb[1] / 255.0).clamp(0.0, 1.0);
      var b = (rgb[2] / 255.0).clamp(0.0, 1.0);
      if (boostSat != 1.0) {
        final avg = (r + g + b) / 3.0;
        r = (avg + (r - avg) * boostSat).clamp(0.0, 1.0);
        g = (avg + (g - avg) * boostSat).clamp(0.0, 1.0);
        b = (avg + (b - avg) * boostSat).clamp(0.0, 1.0);
      }
      final ri = (r * darken * 255).round().clamp(0, 255);
      final gi = (g * darken * 255).round().clamp(0, 255);
      final bi = (b * darken * 255).round().clamp(0, 255);
      return (0xFF << 24) | (ri << 16) | (gi << 8) | bi;
    }

    final primary = toArgb(ranked[0].rgb, boostSat: 1.12);
    final secondary = toArgb(ranked[1].rgb, darken: 0.78);
    final accent = toArgb(ranked[2].rgb, boostSat: 1.25);
    // Darkest cluster pushed deeper for crisp dark base
    final byDark = List.of(ranked)..sort((a, b) => a.luma.compareTo(b.luma));
    final darkBase = toArgb(byDark.first.rgb, darken: 0.42);

    return TrackPalette(
      primary: primary,
      secondary: secondary,
      accent: accent,
      darkBase: darkBase,
    );
  }
}
