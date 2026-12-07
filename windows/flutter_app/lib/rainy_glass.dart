import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

enum RainyGlassMode {
  auto('auto'),
  alwaysOn('alwaysOn'),
  off('off');

  const RainyGlassMode(this.wire);
  final String wire;

  static RainyGlassMode fromWire(Object? raw) => switch (raw?.toString()) {
    'alwaysOn' => RainyGlassMode.alwaysOn,
    'off' => RainyGlassMode.off,
    _ => RainyGlassMode.auto,
  };
}

enum RainIntensity {
  light('light', 0.38, 0.34),
  moderate('moderate', 0.70, 0.44),
  heavy('heavy', 1.0, 0.52);

  const RainIntensity(
    this.wire,
    this.shaderAmount,
    this.fogOpacity,
  );
  final String wire;
  final double shaderAmount;
  final double fogOpacity;

  static RainIntensity fromWire(Object? raw) => switch (raw?.toString()) {
    'light' => RainIntensity.light,
    'heavy' => RainIntensity.heavy,
    _ => RainIntensity.moderate,
  };
}

enum RainIntensityPref {
  auto('auto'),
  light('light'),
  moderate('moderate'),
  heavy('heavy');

  const RainIntensityPref(this.wire);
  final String wire;

  RainIntensity? get fixedIntensity => switch (this) {
    RainIntensityPref.auto => null,
    RainIntensityPref.light => RainIntensity.light,
    RainIntensityPref.moderate => RainIntensity.moderate,
    RainIntensityPref.heavy => RainIntensity.heavy,
  };

  static RainIntensityPref fromWire(Object? raw) => switch (raw?.toString()) {
    'light' => RainIntensityPref.light,
    'moderate' => RainIntensityPref.moderate,
    'heavy' => RainIntensityPref.heavy,
    _ => RainIntensityPref.auto,
  };
}

class RainyGlassState {
  final RainyGlassMode mode;
  final RainIntensityPref intensityPreference;
  final String autoTriggeredDateKey;
  final RainIntensity? autoTriggeredIntensity;
  final String autoTriggeredSubject;
  final String autoTriggeredScore;

  const RainyGlassState({
    this.mode = RainyGlassMode.auto,
    this.intensityPreference = RainIntensityPref.auto,
    this.autoTriggeredDateKey = '',
    this.autoTriggeredIntensity,
    this.autoTriggeredSubject = '',
    this.autoTriggeredScore = '',
  });

  static String dayKey([DateTime? date]) {
    final d = date ?? DateTime.now();
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  factory RainyGlassState.fromPreferences(Map<String, dynamic> prefs) {
    final autoIntRaw = prefs['rainyAutoIntensity']?.toString() ?? '';
    final rawScore = prefs['rainyAutoScore']?.toString() ?? '';
    final parsedTrigger = rawScore.isEmpty
        ? null
        : LowGradeDetector.extractNumericGrade(rawText: rawScore);
    final staleFalseTrigger = parsedTrigger != null && parsedTrigger > 4.0;
    return RainyGlassState(
      mode: RainyGlassMode.fromWire(prefs['rainyGlassMode']),
      intensityPreference: RainIntensityPref.fromWire(
        prefs['rainyIntensityPref'],
      ),
      autoTriggeredDateKey: staleFalseTrigger
          ? ''
          : (prefs['rainyAutoDate']?.toString() ?? ''),
      autoTriggeredIntensity: staleFalseTrigger || autoIntRaw.isEmpty
          ? null
          : RainIntensity.fromWire(autoIntRaw),
      autoTriggeredSubject: staleFalseTrigger
          ? ''
          : (prefs['rainyAutoSubject']?.toString() ?? ''),
      autoTriggeredScore: staleFalseTrigger ? '' : rawScore,
    );
  }

  bool isActiveOn([DateTime? date]) => switch (mode) {
    RainyGlassMode.alwaysOn => true,
    RainyGlassMode.off => false,
    RainyGlassMode.auto => autoTriggeredDateKey == dayKey(date),
  };

  bool get isActiveToday => isActiveOn();

  RainIntensity get effectiveIntensity =>
      intensityPreference.fixedIntensity ??
      autoTriggeredIntensity ??
      RainIntensity.moderate;
}

class LowGradeDetectionResult {
  final RainIntensity intensity;
  final String subject;
  final String scoreDisplay;
  final double lowestNumeric;

  const LowGradeDetectionResult({
    required this.intensity,
    required this.subject,
    required this.scoreDisplay,
    required this.lowestNumeric,
  });
}

class LowGradeDetector {
  static double? extractNumericGrade({
    String? rawText,
    num? earned,
    num? possible,
  }) {
    final trimmed = (rawText ?? '').trim();
    if (trimmed.isNotEmpty &&
        trimmed != '-' &&
        trimmed != '—' &&
        !trimmed.contains('%')) {
      final match = RegExp(
        r'^(\d+(?:\.\d+)?)\s*(?:/\s*(\d+(?:\.\d+)?))?\s*(?:分|pts?)?$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (match != null) {
        final numeric = double.tryParse(match.group(1) ?? '');
        final denomRaw = match.group(2);
        final denom = denomRaw == null ? null : double.tryParse(denomRaw);
        if (numeric != null && numeric.isFinite && numeric >= 0) {
          if (denom != null && denom != 7 && denom != 8) return null;
          return numeric;
        }
      }
    }
    if (earned != null && earned.isFinite && earned >= 0) {
      if (possible != null && possible != 7 && possible != 8) {
        return null;
      }
      return earned.toDouble();
    }
    return null;
  }

  static ({
    LowGradeDetectionResult? detection,
    Map<String, String> nextSignatures,
  })
  evaluateUpdate({
    required List<Map<String, dynamic>> tasks,
    required Map<String, dynamic> previousSignatures,
    bool hasBaseline = true,
    RainIntensity Function()? randomPicker,
  }) {
    final nextSignatures = <String, String>{
      for (final e in previousSignatures.entries) e.key: e.value.toString(),
    };
    Map<String, dynamic>? hitTask;
    double? lowestNumeric;
    var hitDisplay = '';

    for (final raw in tasks) {
      final id =
          (raw['remoteIdentifier'] ??
                  raw['externalIdentifier'] ??
                  raw['id'] ??
                  '')
              .toString()
              .trim();
      if (id.isEmpty) continue;

      final numeric = extractNumericGrade(
        rawText: raw['remoteGradeText']?.toString(),
        earned: raw['remoteScoreEarned'] as num?,
        possible: raw['remoteScorePossible'] as num?,
      );
      if (numeric == null) continue;

      final sig = numeric.toStringAsFixed(3);
      final prev = nextSignatures[id];
      nextSignatures[id] = sig;

      if (!hasBaseline || prev == sig || numeric > 4.0) continue;

      final text = (raw['remoteGradeText'] ?? '').toString().trim();
      final display = text.isNotEmpty
          ? text
          : (numeric == numeric.floorToDouble()
                ? numeric.toInt().toString()
                : numeric.toStringAsFixed(1));

      if (lowestNumeric == null || numeric < lowestNumeric) {
        lowestNumeric = numeric;
        hitTask = raw;
        hitDisplay = display;
      }
    }

    if (hitTask == null || lowestNumeric == null) {
      return (detection: null, nextSignatures: nextSignatures);
    }

    final RainIntensity intensity;
    if (lowestNumeric <= 2.0) {
      intensity = RainIntensity.heavy;
    } else if (randomPicker != null) {
      intensity = randomPicker();
    } else {
      const all = RainIntensity.values;
      intensity = all[math.Random().nextInt(all.length)];
    }

    final subject = (hitTask['subject'] ?? hitTask['title'] ?? '')
        .toString()
        .trim();

    return (
      detection: LowGradeDetectionResult(
        intensity: intensity,
        subject: subject,
        scoreDisplay: hitDisplay,
        lowestNumeric: lowestNumeric,
      ),
      nextSignatures: nextSignatures,
    );
  }
}

class _RainyShaderAssets {
  static ui.FragmentProgram? program;
  static ui.Image? dayPhoto;
  static ui.Image? nightPhoto;
  static ui.Image? fogTexture;
  static bool _loading = false;
  static int _activeBackdrops = 0;
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  static void acquire() {
    _activeBackdrops++;
    ensureLoaded();
  }

  static void release() {
    if (_activeBackdrops > 0) _activeBackdrops--;
    if (_activeBackdrops == 0) {
      dayPhoto?.dispose();
      nightPhoto?.dispose();
      fogTexture?.dispose();
      dayPhoto = null;
      nightPhoto = null;
      fogTexture = null;
    }
  }

  static void ensureLoaded() {
    if (_loading || (program != null && fogTexture != null)) return;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    _loading = true;
    unawaited(_loadAll());
  }

  static Future<void> _loadAll() async {
    try {
      program ??= await _loadProgram(const [
        'shaders/rainy_window.frag',
        'packages/planora/shaders/rainy_window.frag',
      ]);
      dayPhoto ??= await _loadImage(const [
        'assets/rainy_forest_day.jpg',
        'packages/planora/assets/rainy_forest_day.jpg',
      ]);
      nightPhoto ??= await _loadImage(const [
        'assets/rainy_city_night.jpg',
        'packages/planora/assets/rainy_city_night.jpg',
      ]);
      fogTexture ??= await _loadImage(const [
        'assets/rainy_glass_texture.jpg',
        'packages/planora/assets/rainy_glass_texture.jpg',
      ]);
      if (_activeBackdrops == 0) {
        release();
      } else {
        version.value++;
      }
    } finally {
      _loading = false;
    }
  }

  static Future<ui.FragmentProgram?> _loadProgram(List<String> keys) async {
    for (final key in keys) {
      try {
        return await ui.FragmentProgram.fromAsset(key);
      } catch (_) {}
    }
    return null;
  }

  static Future<ui.Image?> _loadImage(List<String> keys) async {
    for (final key in keys) {
      try {
        final data = await rootBundle.load(key);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        final frame = await codec.getNextFrame();
        return frame.image;
      } catch (_) {}
    }
    return null;
  }
}

class RainyFogBackdrop extends StatefulWidget {
  final RainIntensity intensity;
  const RainyFogBackdrop({super.key, required this.intensity});

  @override
  State<RainyFogBackdrop> createState() => _RainyFogBackdropState();
}

class _RainyFogBackdropState extends State<RainyFogBackdrop>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<double> _elapsedSeconds = ValueNotifier<double>(0.0);
  int _lastStepMicros = -100000;
  static const int _frameIntervalMicros = 41666; // ~24 fps for low GPU & battery load.

  @override
  void initState() {
    super.initState();
    _RainyShaderAssets.acquire();
    _ticker = createTicker((elapsed) {
      final micros = elapsed.inMicroseconds;
      if (micros - _lastStepMicros < _frameIntervalMicros) return;
      _lastStepMicros = micros;
      _elapsedSeconds.value = (micros / 1000000.0) % 3600.0;
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _elapsedSeconds.dispose();
    _RainyShaderAssets.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final photoAsset = dark
        ? 'assets/rainy_city_night.jpg'
        : 'assets/rainy_forest_day.jpg';
    final fog = widget.intensity.fogOpacity;

    return ValueListenableBuilder<int>(
      valueListenable: _RainyShaderAssets.version,
      builder: (context, _, _) {
        final program = _RainyShaderAssets.program;
        final photo = dark
            ? _RainyShaderAssets.nightPhoto
            : _RainyShaderAssets.dayPhoto;
        final fogTex = _RainyShaderAssets.fogTexture;

        if (program != null && photo != null && fogTex != null) {
          return IgnorePointer(
            child: RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: _elapsedSeconds,
                builder: (context, elapsed, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _RainyShaderPainter(
                    program: program,
                    photo: photo,
                    fogTexture: fogTex,
                    elapsedSeconds: elapsed,
                    rainAmount: widget.intensity.shaderAmount,
                    dark: dark,
                  ),
                ),
              ),
            ),
          );
        }

        // Fallback when shaders/assets are still warming up or inside FLUTTER_TEST.
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(photoAsset, fit: BoxFit.cover, gaplessPlayback: true),
            Image.asset(
              'assets/rainy_glass_texture.jpg',
              fit: BoxFit.cover,
              gaplessPlayback: true,
              color: Colors.white.withValues(alpha: dark ? 0.24 : 0.34),
              colorBlendMode: BlendMode.overlay,
            ),
            BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: dark
                        ? [
                            const Color(0xff0c1420).withValues(alpha: fog * 0.65),
                            const Color(0xff090f18).withValues(alpha: fog * 0.72),
                          ]
                        : [
                            const Color(0xffe6efec).withValues(alpha: fog * 0.62),
                            const Color(0xffd6e2de).withValues(alpha: fog * 0.56),
                          ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RainyShaderPainter extends CustomPainter {
  final ui.FragmentProgram program;
  final ui.Image photo;
  final ui.Image fogTexture;
  final double elapsedSeconds;
  final double rainAmount;
  final bool dark;

  const _RainyShaderPainter({
    required this.program,
    required this.photo,
    required this.fogTexture,
    required this.elapsedSeconds,
    required this.rainAmount,
    required this.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final shader = program.fragmentShader();
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, elapsedSeconds);
    shader.setFloat(3, rainAmount);
    shader.setFloat(4, dark ? 1.0 : 0.0);
    shader.setImageSampler(0, photo);
    shader.setImageSampler(1, fogTexture);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_RainyShaderPainter old) =>
      old.elapsedSeconds != elapsedSeconds ||
      old.rainAmount != rainAmount ||
      old.dark != dark ||
      old.photo != photo ||
      old.fogTexture != fogTexture;
}
