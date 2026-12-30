import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_gpt/core/ui/adaptive_weather_logo.dart';
import 'package:weather_gpt/core/ui/dynamic_app_icon_service.dart';
import 'package:weather_gpt/features/profile/screens/settings_screen.dart';
import 'package:weather_gpt/features/profile/widgets/app_icon_sheet.dart';
import 'package:weather_gpt/main.dart';

void main() {
  const channel = MethodChannel('com.example.weather_gpt/app_icon');
  final calls = <MethodCall>[];
  String nativeIcon = 'default';

  setUp(() {
    calls.clear();
    nativeIcon = 'default';
    SharedPreferences.setMockInitialValues({});
    DynamicAppIconService.instance.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'isSupported':
              return true;
            case 'getCurrentIcon':
              return nativeIcon;
            case 'setIcon':
              final key = (call.arguments as Map)['iconKey'] as String;
              if (key == nativeIcon) return false;
              nativeIcon = key;
              return true;
            default:
              return null;
          }
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('WeatherLogoState.fromTelemetry', () {
    test('maps all core WMO codes, day/night, heatwave, wind, and sunset', () {
      expect(
        WeatherLogoState.fromTelemetry({'weather_code': 95, 'is_day': 1}),
        WeatherLogoState.thunderstorm,
      );
      expect(
        WeatherLogoState.fromTelemetry({'weather_code': 73, 'is_day': 1}),
        WeatherLogoState.snowfall,
      );
      expect(
        WeatherLogoState.fromTelemetry({'weather_code': 45, 'is_day': 1}),
        WeatherLogoState.foggy,
      );
      expect(
        WeatherLogoState.fromTelemetry({'weather_code': 61, 'is_day': 1}),
        WeatherLogoState.rainy,
      );
      expect(
        WeatherLogoState.fromTelemetry({'weather_code': 61, 'is_day': 0}),
        WeatherLogoState.rainyNight,
      );
      expect(
        WeatherLogoState.fromTelemetry({'weather_code': 0, 'is_day': 0}),
        WeatherLogoState.clearNight,
      );
      expect(
        WeatherLogoState.fromTelemetry({
          'weather_code': 0,
          'is_day': 1,
          'temperature': 42,
        }),
        WeatherLogoState.heatwave,
      );
      expect(
        WeatherLogoState.fromTelemetry({
          'weather_code': 1,
          'is_day': 1,
          'wind_speed': 38,
        }),
        WeatherLogoState.windy,
      );
      expect(
        WeatherLogoState.fromTelemetry({'weather_code': 3, 'is_day': 1}),
        WeatherLogoState.overcast,
      );
      expect(
        WeatherLogoState.fromTelemetry(
          {'weather_code': 0, 'is_day': 1},
          now: DateTime(2026, 12, 30, 17, 30),
        ),
        WeatherLogoState.sunset,
      );
      expect(
        WeatherLogoState.fromTelemetry(
          {'weather_code': 0, 'is_day': 1, 'temperature': 26},
          now: DateTime(2026, 12, 30, 11, 0),
        ),
        WeatherLogoState.sunny,
      );
      expect(
        WeatherLogoState.fromTelemetry(null),
        WeatherLogoState.partlyCloudy,
      );
    });
  });

  group('DynamicAppIconService', () {
    test('Android auto switch is opt-in and enforces 2-hour cooldown', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final svc = DynamicAppIconService.instance;
      await svc.init(cachedTelemetry: {'weather_code': 61, 'is_day': 1});
      expect(svc.currentLogoState.value, WeatherLogoState.rainy);
      expect(svc.autoReactiveEnabled.value, isFalse);

      // Off by default: backgrounding does not call setIcon.
      final first = await svc.onAppBackgrounded(now: DateTime(2026, 12, 30, 10));
      expect(first, isFalse);
      expect(calls.where((c) => c.method == 'setIcon'), isEmpty);

      // Opt in: first background swap applies immediately.
      await svc.setAutoReactiveEnabled(true);
      final second = await svc.onAppBackgrounded(
        now: DateTime(2026, 12, 30, 10),
      );
      expect(second, isTrue);
      expect(nativeIcon, 'rainy');
      expect(svc.selectedIconKey.value, 'rainy');

      // Change weather within cooldown: swap is deferred.
      svc.updateFromTelemetry({'weather_code': 95, 'is_day': 1});
      final withinCooldown = await svc.onAppBackgrounded(
        now: DateTime(2026, 12, 30, 11),
      );
      expect(withinCooldown, isFalse);
      expect(nativeIcon, 'rainy');

      // After 2+ hours: swap succeeds.
      final afterCooldown = await svc.onAppBackgrounded(
        now: DateTime(2026, 12, 30, 12, 5),
      );
      expect(afterCooldown, isTrue);
      expect(nativeIcon, 'thunderstorm');
    });

    test('iOS enforces manual-only icon switching', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final svc = DynamicAppIconService.instance;
      await svc.init(cachedTelemetry: {'weather_code': 95, 'is_day': 1});
      expect(svc.supportsAutomaticBackgroundSwitch, isFalse);
      expect(svc.isIosManualOnly, isTrue);

      await svc.setAutoReactiveEnabled(true);
      expect(svc.autoReactiveEnabled.value, isFalse);
      expect(await svc.onAppBackgrounded(), isFalse);

      // Manual selection works and routes through MethodChannel.
      expect(await svc.applyManualIcon('sunset'), isTrue);
      expect(nativeIcon, 'sunset');
      expect(svc.selectedIconKey.value, 'sunset');
    });
  });

  group('AdaptiveWeatherLogo & Settings UI', () {
    testWidgets('home screen renders AdaptiveWeatherLogo without stalling settle', (
      tester,
    ) async {
      DynamicAppIconService.instance.currentLogoState.value =
          WeatherLogoState.thunderstorm;
      await tester.pumpWidget(const WeatherGptApp());
      await tester.pumpAndSettle();
      expect(find.byType(AdaptiveWeatherLogo), findsOneWidget);
      expect(
        find.bySemanticsLabel('Weather GPT Thunderstorm logo'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Settings exposes Android opt-in switch and 12-state picker',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
        await tester.pumpAndSettle();
        expect(find.text('Weather-reactive app icon'), findsOneWidget);

        await tester.tap(find.text('Choose app icon & logo'));
        await tester.pumpAndSettle();
        expect(find.byType(AppIconPickerSheet), findsOneWidget);
        expect(find.text('Classic default icon'), findsOneWidget);
        expect(find.text('Sunset'), findsOneWidget);
        expect(find.text('Play motion'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'Settings hides auto-reactive switch on iOS',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
        await tester.pumpAndSettle();
        expect(find.text('Weather-reactive app icon'), findsNothing);
        expect(find.text('Choose app icon & logo'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  });
}
