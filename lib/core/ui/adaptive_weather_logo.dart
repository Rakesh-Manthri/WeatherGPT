import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Twelve weather-reactive brand states ported from `website/src/WeatherLogo.jsx`.
enum WeatherLogoState {
  partlyCloudy(
    id: 'partly_cloudy',
    label: 'Partly cloudy',
    androidAlias: 'LauncherPartlyCloudy',
    iosIconName: 'WeatherIconPartlyCloudy',
    skyTop: Color(0xFF0874D4),
    skyBottom: Color(0xFF0CCDE4),
    cloudLight: Color(0xFFFFFFFF),
    cloudMid: Color(0xFFE2F1F9),
    cloudShade: Color(0xFFB9D9E8),
  ),
  sunny(
    id: 'sunny',
    label: 'Sunny',
    androidAlias: 'LauncherSunny',
    iosIconName: 'WeatherIconSunny',
    skyTop: Color(0xFF1184E9),
    skyBottom: Color(0xFF66E5FA),
    cloudLight: Color(0xFFFFFFFF),
    cloudMid: Color(0xFFE2F1F9),
    cloudShade: Color(0xFFB9D9E8),
  ),
  overcast(
    id: 'overcast',
    label: 'Overcast',
    androidAlias: 'LauncherOvercast',
    iosIconName: 'WeatherIconOvercast',
    skyTop: Color(0xFF526786),
    skyBottom: Color(0xFFA9C6D9),
    cloudLight: Color(0xFFF3FAFF),
    cloudMid: Color(0xFFBDD1E4),
    cloudShade: Color(0xFF7E9CBB),
  ),
  rainy(
    id: 'rainy',
    label: 'Rainy',
    androidAlias: 'LauncherRainy',
    iosIconName: 'WeatherIconRainy',
    skyTop: Color(0xFF184069),
    skyBottom: Color(0xFF4B9AC4),
    cloudLight: Color(0xFFF3FAFF),
    cloudMid: Color(0xFFBDD1E4),
    cloudShade: Color(0xFF7E9CBB),
  ),
  thunderstorm(
    id: 'thunderstorm',
    label: 'Thunderstorm',
    androidAlias: 'LauncherThunderstorm',
    iosIconName: 'WeatherIconThunderstorm',
    skyTop: Color(0xFF28204F),
    skyBottom: Color(0xFF656DC0),
    cloudLight: Color(0xFFC5C7F3),
    cloudMid: Color(0xFF8992CB),
    cloudShade: Color(0xFF4A488A),
  ),
  snowfall(
    id: 'snowfall',
    label: 'Snowfall',
    androidAlias: 'LauncherSnowfall',
    iosIconName: 'WeatherIconSnowfall',
    skyTop: Color(0xFF5486B9),
    skyBottom: Color(0xFF8AC8E4),
    cloudLight: Color(0xFFFFFFFF),
    cloudMid: Color(0xFFE2F1F9),
    cloudShade: Color(0xFFB9D9E8),
  ),
  foggy(
    id: 'foggy',
    label: 'Foggy',
    androidAlias: 'LauncherFoggy',
    iosIconName: 'WeatherIconFoggy',
    skyTop: Color(0xFF718B9E),
    skyBottom: Color(0xFFC8D9DC),
    cloudLight: Color(0xFFFFFFFF),
    cloudMid: Color(0xFFE2F1F9),
    cloudShade: Color(0xFFB9D9E8),
  ),
  windy(
    id: 'windy',
    label: 'Windy',
    androidAlias: 'LauncherWindy',
    iosIconName: 'WeatherIconWindy',
    skyTop: Color(0xFF127995),
    skyBottom: Color(0xFF63D8C6),
    cloudLight: Color(0xFFFFFFFF),
    cloudMid: Color(0xFFE2F1F9),
    cloudShade: Color(0xFFB9D9E8),
  ),
  clearNight(
    id: 'clear_night',
    label: 'Clear night',
    androidAlias: 'LauncherClearNight',
    iosIconName: 'WeatherIconClearNight',
    skyTop: Color(0xFF101647),
    skyBottom: Color(0xFF4552AE),
    cloudLight: Color(0xFFDFEBFF),
    cloudMid: Color(0xFF99ACE4),
    cloudShade: Color(0xFF5867AD),
  ),
  rainyNight(
    id: 'rainy_night',
    label: 'Rainy night',
    androidAlias: 'LauncherRainyNight',
    iosIconName: 'WeatherIconRainyNight',
    skyTop: Color(0xFF0C1839),
    skyBottom: Color(0xFF205583),
    cloudLight: Color(0xFFDFEBFF),
    cloudMid: Color(0xFF99ACE4),
    cloudShade: Color(0xFF5867AD),
  ),
  heatwave(
    id: 'heatwave',
    label: 'Heatwave',
    androidAlias: 'LauncherHeatwave',
    iosIconName: 'WeatherIconHeatwave',
    skyTop: Color(0xFFEE4D2A),
    skyBottom: Color(0xFFFFBE44),
    cloudLight: Color(0xFFFFFFFF),
    cloudMid: Color(0xFFE2F1F9),
    cloudShade: Color(0xFFB9D9E8),
  ),
  sunset(
    id: 'sunset',
    label: 'Sunset',
    androidAlias: 'LauncherSunset',
    iosIconName: 'WeatherIconSunset',
    skyTop: Color(0xFF8353BA),
    skyBottom: Color(0xFFFF9957),
    cloudLight: Color(0xFFFFF4D6),
    cloudMid: Color(0xFFFFC0AD),
    cloudShade: Color(0xFFCC81A1),
  );

  const WeatherLogoState({
    required this.id,
    required this.label,
    required this.androidAlias,
    required this.iosIconName,
    required this.skyTop,
    required this.skyBottom,
    required this.cloudLight,
    required this.cloudMid,
    required this.cloudShade,
  });

  final String id;
  final String label;
  final String androidAlias;
  final String iosIconName;
  final Color skyTop;
  final Color skyBottom;
  final Color cloudLight;
  final Color cloudMid;
  final Color cloudShade;

  bool get hasSun =>
      this == sunny ||
      this == heatwave ||
      this == sunset ||
      this == partlyCloudy;
  bool get isNight => this == clearNight || this == rainyNight;
  bool get hasSecondaryCloud =>
      this == thunderstorm || this == overcast || this == rainy;

  static WeatherLogoState? fromId(String? id) {
    if (id == null) return null;
    for (final state in WeatherLogoState.values) {
      if (state.id == id) return state;
    }
    return null;
  }

  /// Maps Open-Meteo / WeatherNext telemetry maps to one of the 12 logo states.
  static WeatherLogoState fromTelemetry(
    Map<String, dynamic>? data, {
    DateTime? now,
  }) {
    if (data == null || data.isEmpty) return WeatherLogoState.partlyCloudy;

    final rawCode = data['weather_code'] ?? data['weatherCode'];
    final code = rawCode is num ? rawCode.toInt() : int.tryParse('$rawCode');
    final rawTemp = data['temperature'] ?? data['temp'];
    final tempC = rawTemp is num
        ? rawTemp.toDouble()
        : double.tryParse('$rawTemp');
    final rawWind = data['wind_speed'] ?? data['windSpeed'];
    final windKmh = rawWind is num
        ? rawWind.toDouble()
        : double.tryParse('$rawWind');
    final rawIsDay = data['is_day'] ?? data['isDay'];
    final bool isDay = switch (rawIsDay) {
      false || 0 || '0' || 'false' => false,
      true || 1 || '1' || 'true' => true,
      _ => ((now ?? DateTime.now()).hour >= 6 && (now ?? DateTime.now()).hour < 19),
    };
    final hour = (now ?? DateTime.now()).hour;
    final condition = (data['condition'] ?? '').toString().toLowerCase();

    // Severe precipitation & obscuration take precedence over temperature/wind.
    if (code == 95 ||
        code == 96 ||
        code == 99 ||
        condition.contains('thunder') ||
        condition.contains('storm')) {
      return WeatherLogoState.thunderstorm;
    }
    if ((code != null &&
            ((code >= 71 && code <= 77) || code == 85 || code == 86)) ||
        condition.contains('snow')) {
      return WeatherLogoState.snowfall;
    }
    if (code == 45 ||
        code == 48 ||
        condition.contains('fog') ||
        condition.contains('mist') ||
        condition.contains('haze')) {
      return WeatherLogoState.foggy;
    }
    if ((code != null &&
            ((code >= 51 && code <= 67) || (code >= 80 && code <= 82))) ||
        condition.contains('rain') ||
        condition.contains('drizzle') ||
        condition.contains('shower')) {
      return isDay ? WeatherLogoState.rainy : WeatherLogoState.rainyNight;
    }

    if (!isDay) return WeatherLogoState.clearNight;

    if (tempC != null && tempC >= 40.0) {
      return WeatherLogoState.heatwave;
    }
    if (windKmh != null && windKmh >= 32.0) {
      return WeatherLogoState.windy;
    }
    if (code == 3 || condition.contains('overcast')) {
      return WeatherLogoState.overcast;
    }
    if ((code == 0 || code == 1 || code == 2 || code == null) &&
        (hour == 17 || hour == 18)) {
      return WeatherLogoState.sunset;
    }
    if (code == 0 || condition.contains('clear') || condition.contains('sunny')) {
      return WeatherLogoState.sunny;
    }
    return WeatherLogoState.partlyCloudy;
  }
}

/// Weather-reactive brand tile matching the 12 adaptive logos on the website.
///
/// By default it runs a smooth finite transition when mounted or when [state]
/// changes (battery-friendly and safe with `pumpAndSettle`). Set
/// [continuousAnimation] to true in galleries/previews for ambient looping.
class AdaptiveWeatherLogo extends StatefulWidget {
  const AdaptiveWeatherLogo({
    super.key,
    required this.state,
    this.size = 56,
    this.rounded = true,
    this.continuousAnimation = false,
  });

  final WeatherLogoState state;
  final double size;
  final bool rounded;
  final bool continuousAnimation;

  @override
  State<AdaptiveWeatherLogo> createState() => _AdaptiveWeatherLogoState();
}

class _AdaptiveWeatherLogoState extends State<AdaptiveWeatherLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.continuousAnimation
          ? const Duration(seconds: 4)
          : const Duration(milliseconds: 850),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation(restart: true);
  }

  @override
  void didUpdateWidget(covariant AdaptiveWeatherLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.continuousAnimation != widget.continuousAnimation) {
      _controller.duration = widget.continuousAnimation
          ? const Duration(seconds: 4)
          : const Duration(milliseconds: 850);
      _syncAnimation(restart: true);
    } else if (oldWidget.state != widget.state && !widget.continuousAnimation) {
      _syncAnimation(restart: true);
    }
  }

  void _syncAnimation({bool restart = false}) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _controller.value = 1.0;
      _controller.stop();
      return;
    }
    if (widget.continuousAnimation) {
      if (!_controller.isAnimating || restart) {
        _controller.repeat();
      }
    } else if (restart) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: 'Weather GPT ${widget.state.label} logo',
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        child: AnimatedBuilder(
          key: ValueKey(widget.state),
          animation: _controller,
          builder: (context, _) {
            final t = widget.continuousAnimation
                ? _controller.value
                : Curves.easeOutCubic.transform(_controller.value);
            return CustomPaint(
              size: Size.square(widget.size),
              painter: _WeatherLogoPainter(
                state: widget.state,
                progress: t,
                continuous: widget.continuousAnimation,
                rounded: widget.rounded,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _WeatherLogoPainter extends CustomPainter {
  const _WeatherLogoPainter({
    required this.state,
    required this.progress,
    required this.continuous,
    required this.rounded,
  });

  final WeatherLogoState state;
  final double progress;
  final bool continuous;
  final bool rounded;

  static const _stars = <Offset>[
    Offset(188, 595),
    Offset(299, 193),
    Offset(594, 218),
    Offset(765, 318),
    Offset(997, 219),
    Offset(1098, 489),
    Offset(930, 436),
    Offset(161, 370),
  ];

  static Path _buildCloudPath() {
    return Path()
      ..moveTo(466, 960)
      ..cubicTo(373, 960, 299, 884, 299, 790)
      ..cubicTo(299, 710, 355, 644, 427, 625)
      ..cubicTo(430, 503, 527, 406, 652, 406)
      ..cubicTo(750, 406, 833, 471, 863, 560)
      ..cubicTo(992, 529, 1110, 628, 1110, 758)
      ..cubicTo(1110, 872, 1020, 960, 907, 960)
      ..close();
  }

  static Path _buildFrontHighlight() {
    return Path()
      ..moveTo(510, 820)
      ..cubicTo(525, 774, 560, 747, 608, 753)
      ..cubicTo(609, 681, 690, 616, 773, 641)
      ..cubicTo(790, 599, 828, 569, 863, 560)
      ..lineTo(1200, 450)
      ..lineTo(1200, 1010)
      ..lineTo(470, 1010)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 1280.0;
    final phase = continuous ? progress * 2 * math.pi : (1 - progress) * 0.6;
    final floatY = continuous
        ? math.sin(phase) * 18.0
        : (1 - progress) * 26.0;
    final pulse = continuous ? 1.0 + math.sin(phase) * 0.045 : 0.94 + progress * 0.06;

    canvas.save();
    canvas.scale(s, s);

    const tileRect = Rect.fromLTWH(0, 0, 1280, 1280);
    if (rounded) {
      canvas.clipRRect(RRect.fromRectAndRadius(tileRect, const Radius.circular(300)));
    } else {
      canvas.clipRect(tileRect);
    }

    // Sky gradient.
    final isSunset = state == WeatherLogoState.sunset;
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isSunset
            ? [state.skyTop, const Color(0xFFF58F85), state.skyBottom]
            : [state.skyTop, state.skyBottom],
        stops: isSunset ? const [0.0, 0.54, 1.0] : const [0.0, 1.0],
      ).createShader(tileRect);
    canvas.drawRect(tileRect, skyPaint);

    if (isSunset) {
      canvas.drawRect(
        tileRect,
        Paint()..color = const Color(0xFFFFB476).withValues(alpha: 0.12),
      );
    }

    // Night moon + stars.
    if (state.isNight) {
      for (var i = 0; i < _stars.length; i++) {
        final twinkle = continuous
            ? 0.45 + 0.55 * (0.5 + 0.5 * math.sin(phase + i * 0.9))
            : 0.85;
        canvas.drawCircle(
          _stars[i],
          7,
          Paint()..color = Colors.white.withValues(alpha: twinkle),
        );
      }
      _drawRadialGlow(
        canvas,
        const Offset(410, 453),
        360,
        const Color(0xFF75BEFF),
        0.65,
      );
      final moonOuter = Path()
        ..addOval(Rect.fromCircle(center: const Offset(410, 453), radius: 206));
      final moonCut = Path()
        ..addOval(Rect.fromCircle(center: const Offset(495, 392), radius: 183));
      final crescent = Path.combine(PathOperation.difference, moonOuter, moonCut);
      canvas.drawPath(crescent, Paint()..color = const Color(0xFFFFF3D4));
    }

    // Sun + rays.
    if (state.hasSun) {
      final isSunny = state == WeatherLogoState.sunny;
      final isHot = state == WeatherLogoState.heatwave;
      final sunCenter = isSunny
          ? const Offset(487, 428)
          : isSunset
          ? const Offset(370, 620)
          : const Offset(426, 534);
      final haloRadius = (isSunny ? 425.0 : 392.0) * pulse;
      final coreRadius = isSunny ? 270.0 : 235.0;

      _drawRadialGlow(canvas, sunCenter, haloRadius, const Color(0xFFFFF1AB), 0.68);
      final sunRect = Rect.fromCircle(center: sunCenter, radius: coreRadius);
      canvas.drawCircle(
        sunCenter,
        coreRadius,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.28, -0.36),
            radius: 0.95,
            colors: [
              const Color(0xFFFFF8A2),
              const Color(0xFFFFE36B),
              isHot ? const Color(0xFFFF9B27) : const Color(0xFFFFB542),
              const Color(0xFFFFDB87),
            ],
            stops: const [0.0, 0.55, 0.96, 1.0],
          ).createShader(sunRect),
      );
      if (isSunny) {
        final rayPaint = Paint()
          ..color = const Color(0xFFFFF6C2)
          ..strokeWidth = 20
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 10; i++) {
          final angle = (i * 24 - 108) * math.pi / 180 + (continuous ? phase * 0.12 : 0);
          final dir = Offset(math.cos(angle), math.sin(angle));
          canvas.drawLine(
            sunCenter + dir * 310,
            sunCenter + dir * 350,
            rayPaint,
          );
        }
      }
    }

    // Heat waves.
    if (state == WeatherLogoState.heatwave) {
      final heatPaint = Paint()
        ..color = const Color(0xFFFFF6DD).withValues(alpha: 0.78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 15
        ..strokeCap = StrokeCap.round;
      for (final (idx, x) in [724.0, 807.0, 890.0].indexed) {
        final shift = continuous ? math.sin(phase + idx * 1.1) * 14 : 0.0;
        final wave = Path()
          ..moveTo(x, 348 + shift)
          ..quadraticBezierTo(x - 24, 316 + shift, x, 284 + shift)
          ..quadraticBezierTo(x + 24, 252 + shift, x, 222 + shift);
        canvas.drawPath(wave, heatPaint);
      }
    }

    final cloud = _buildCloudPath();
    final cloudPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: const Alignment(-0.9, 1.035),
        colors: [state.cloudLight, state.cloudMid, state.cloudShade, state.cloudMid],
        stops: const [0.0, 0.63, 0.90, 1.0],
      ).createShader(const Rect.fromLTWH(299, 406, 811, 554));

    if (state.hasSecondaryCloud) {
      canvas.save();
      canvas.translate(-82, 54);
      canvas.scale(0.8);
      canvas.drawPath(
        cloud,
        Paint()
          ..shader = cloudPaint.shader
          ..color = Colors.white.withValues(alpha: 0.52),
      );
      canvas.restore();
    }

    // Primary cloud with drop shadow and rim shading.
    canvas.save();
    if (state == WeatherLogoState.overcast || state == WeatherLogoState.partlyCloudy) {
      canvas.translate(0, floatY);
    }
    canvas.save();
    canvas.translate(8, 45);
    canvas.drawPath(
      cloud,
      Paint()
        ..color = const Color(0xFF162C55).withValues(alpha: 0.23)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
    );
    canvas.restore();

    canvas.save();
    canvas.clipPath(cloud);
    canvas.drawPath(cloud, cloudPaint);
    _drawRadialGlow(canvas, const Offset(582, 547), 245, state.cloudLight, 1.0);
    _drawRadialGlow(canvas, const Offset(779, 667), 227, state.cloudShade, 0.36);
    if (state.hasSun) {
      _drawRadialGlow(canvas, const Offset(454, 556), 285, const Color(0xFFFFE3A9), 0.65);
    }
    _drawRadialGlow(canvas, const Offset(410, 767), 160, state.cloudLight, 0.55);
    final rimPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          state.cloudLight,
          state.cloudLight.withValues(alpha: 0.9),
          state.cloudMid.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45, 0.76],
      ).createShader(const Rect.fromLTWH(470, 450, 730, 560));
    canvas.drawPath(_buildFrontHighlight(), rimPaint);
    canvas.drawPath(
      cloud,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 42
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
    );
    canvas.restore();
    canvas.restore();

    // Rain / snow.
    if (state == WeatherLogoState.snowfall ||
        state == WeatherLogoState.rainy ||
        state == WeatherLogoState.rainyNight) {
      final isSnow = state == WeatherLogoState.snowfall;
      final stroke = Paint()
        ..color = Colors.white.withValues(alpha: 0.95)
        ..strokeWidth = isSnow ? 12 : 22
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 7; i++) {
        final baseX = 398.0 + i * 95.0;
        final drift = continuous
            ? ((progress * 160 + i * 71 + 32) % 160)
            : ((i * 71 + 32) % 160).toDouble();
        final y = 985.0 + drift;
        if (isSnow) {
          canvas.drawLine(Offset(baseX, y - 26), Offset(baseX, y + 26), stroke);
          canvas.drawLine(Offset(baseX - 23, y - 13), Offset(baseX + 23, y + 13), stroke);
          canvas.drawLine(Offset(baseX - 23, y + 13), Offset(baseX + 23, y - 13), stroke);
        } else {
          canvas.drawLine(Offset(baseX, y), Offset(baseX - 17, y + 41), stroke);
        }
      }
    }

    // Lightning flash + bolt.
    if (state == WeatherLogoState.thunderstorm) {
      final flashAlpha = continuous
          ? 0.14 + 0.18 * math.max(0.0, math.sin(phase * 2))
          : 0.22;
      _drawRadialGlow(
        canvas,
        const Offset(681, 900),
        475,
        const Color(0xFFFFFFC5),
        flashAlpha,
      );
      final bolt = Path()
        ..moveTo(638, 837)
        ..lineTo(521, 1023)
        ..lineTo(665, 1023)
        ..lineTo(615, 1180)
        ..lineTo(820, 946)
        ..lineTo(712, 946)
        ..lineTo(784, 837)
        ..close();
      canvas.drawPath(bolt, Paint()..color = const Color(0xFFFFE38F));
    }

    // Fog / Wind bands.
    if (state == WeatherLogoState.foggy || state == WeatherLogoState.windy) {
      final isFog = state == WeatherLogoState.foggy;
      final breezePaint = Paint()
        ..color = Colors.white.withValues(alpha: isFog ? 0.9 : 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isFog ? 68 : 25
        ..strokeCap = StrokeCap.round
        ..maskFilter = isFog
            ? const MaskFilter.blur(BlurStyle.normal, 18)
            : null;
      for (var i = 0; i < 3; i++) {
        final sway = continuous ? math.sin(phase + i * 1.4) * 28 : 0.0;
        final x0 = 161.0 + i * 84.0 + sway;
        final y0 = 889.0 + i * 87.0;
        final w = 760.0 - i * 113.0;
        final path = Path()..moveTo(x0, y0);
        if (isFog) {
          path.lineTo(x0 + w, y0);
        } else {
          path
            ..lineTo(x0 + w, y0)
            ..cubicTo(
              x0 + w + 78,
              y0,
              x0 + w + 62,
              y0 - 98,
              x0 + w + 9,
              y0 - 77,
            );
        }
        canvas.drawPath(path, breezePaint);
      }
    }

    canvas.restore();
  }

  void _drawRadialGlow(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double opacity,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: opacity),
            color.withValues(alpha: opacity * 0.72),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _WeatherLogoPainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.progress != progress ||
      oldDelegate.continuous != continuous ||
      oldDelegate.rounded != rounded;
}
