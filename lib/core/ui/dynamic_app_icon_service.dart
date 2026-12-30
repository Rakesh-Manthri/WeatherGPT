import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'adaptive_weather_logo.dart';

/// Manages the live in-app [AdaptiveWeatherLogo] state and opt-in native
/// launcher icon switching via platform channels.
///
/// Policy:
/// - In-app logo updates immediately whenever weather telemetry refreshes.
/// - Android launcher icon auto-switching is **opt-in** (default off) and only
///   runs when the app moves to the background, capped to once per [autoCooldown].
/// - iOS always displays a mandatory system alert on icon change and disallows
///   silent background swaps, so iOS supports **manual** selection only.
class DynamicAppIconService {
  DynamicAppIconService._();

  static final DynamicAppIconService instance = DynamicAppIconService._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.weather_gpt/app_icon',
  );
  static const String defaultIconKey = 'default';
  static const String _prefAutoEnabled = 'weathergpt_dynamic_icon_auto';
  static const String _prefSelectedIcon = 'weathergpt_dynamic_icon_selection';
  static const String _prefLastSwitchMs = 'weathergpt_dynamic_icon_last_switch';
  static const Duration autoCooldown = Duration(hours: 2);

  /// Current state rendered by the in-app [AdaptiveWeatherLogo].
  final ValueNotifier<WeatherLogoState> currentLogoState =
      ValueNotifier<WeatherLogoState>(WeatherLogoState.partlyCloudy);

  /// Current persisted launcher icon selection (`'default'` or a state `id`).
  final ValueNotifier<String> selectedIconKey = ValueNotifier<String>(
    defaultIconKey,
  );

  /// Whether Android background auto-switching is enabled. Always false on iOS.
  final ValueNotifier<bool> autoReactiveEnabled = ValueNotifier<bool>(false);

  bool _initialized = false;
  bool _nativeSupported = false;
  bool get isNativeSupported => _nativeSupported;
  bool get supportsAutomaticBackgroundSwitch =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get isIosManualOnly =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> init({Map<String, dynamic>? cachedTelemetry}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedKey = prefs.getString(_prefSelectedIcon) ?? defaultIconKey;
      final savedAuto = supportsAutomaticBackgroundSwitch
          ? (prefs.getBool(_prefAutoEnabled) ?? false)
          : false;

      selectedIconKey.value = _sanitizeIconKey(savedKey);
      autoReactiveEnabled.value = savedAuto;

      if (cachedTelemetry != null) {
        updateFromTelemetry(cachedTelemetry);
      } else {
        final selectedState = WeatherLogoState.fromId(selectedIconKey.value);
        if (selectedState != null && !savedAuto) {
          currentLogoState.value = selectedState;
        }
      }

      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        try {
          final supported = await _channel.invokeMethod<bool>('isSupported');
          _nativeSupported = supported ?? false;
          if (_nativeSupported) {
            final actual = await _channel.invokeMethod<String>('getCurrentIcon');
            if (actual != null && actual.isNotEmpty) {
              selectedIconKey.value = _sanitizeIconKey(actual);
            }
          }
        } on MissingPluginException {
          _nativeSupported = false;
        } on PlatformException catch (e) {
          debugPrint('DynamicAppIconService init error: ${e.message}');
          _nativeSupported = false;
        }
      }
      _initialized = true;
    } catch (e) {
      debugPrint('DynamicAppIconService preferences init error: $e');
    }
  }

  String _sanitizeIconKey(String raw) {
    if (raw == defaultIconKey) return defaultIconKey;
    return WeatherLogoState.fromId(raw) != null ? raw : defaultIconKey;
  }

  /// Updates the live in-app logo immediately from fresh/cached weather data.
  void updateFromTelemetry(Map<String, dynamic>? data, {DateTime? now}) {
    final nextState = WeatherLogoState.fromTelemetry(data, now: now);
    if (currentLogoState.value != nextState) {
      currentLogoState.value = nextState;
    }
  }

  /// Toggles opt-in weather-reactive launcher icon switching (Android only).
  Future<void> setAutoReactiveEnabled(bool enabled) async {
    if (!supportsAutomaticBackgroundSwitch) return;
    autoReactiveEnabled.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoEnabled, enabled);
    } catch (e) {
      debugPrint('Could not persist dynamic icon auto setting: $e');
    }
  }

  /// Applies a user-selected launcher icon immediately (`'default'` or state `id`).
  ///
  /// Explicitly choosing an icon disables automatic weather-reactive switching.
  Future<bool> applyManualIcon(String iconKey) async {
    final safeKey = _sanitizeIconKey(iconKey);
    await setAutoReactiveEnabled(false);

    final state = WeatherLogoState.fromId(safeKey);
    if (state != null) {
      currentLogoState.value = state;
    }

    selectedIconKey.value = safeKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefSelectedIcon, safeKey);
      await prefs.setInt(
        _prefLastSwitchMs,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (e) {
      debugPrint('Could not persist selected app icon: $e');
    }

    return _invokeSetIcon(safeKey);
  }

  /// Called when the app moves to background (`AppLifecycleState.paused`).
  ///
  /// On Android, if the user opted in to weather-reactive icons and the
  /// cooldown has elapsed, swaps the launcher alias to match [currentLogoState].
  Future<bool> onAppBackgrounded({DateTime? now}) async {
    if (!supportsAutomaticBackgroundSwitch) return false;
    if (!_initialized) return false;
    if (!autoReactiveEnabled.value) return false;

    final targetKey = currentLogoState.value.id;
    if (selectedIconKey.value == targetKey) return false;

    final currentTime = now ?? DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastMs = prefs.getInt(_prefLastSwitchMs) ?? 0;
      if (lastMs > 0 &&
          currentTime.millisecondsSinceEpoch - lastMs <
              autoCooldown.inMilliseconds) {
        return false;
      }

      final changed = await _invokeSetIcon(targetKey);
      if (changed) {
        selectedIconKey.value = targetKey;
        await prefs.setString(_prefSelectedIcon, targetKey);
        await prefs.setInt(
          _prefLastSwitchMs,
          currentTime.millisecondsSinceEpoch,
        );
      }
      return changed;
    } catch (e) {
      debugPrint('Background app icon switch skipped: $e');
      return false;
    }
  }

  Future<bool> _invokeSetIcon(String iconKey) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>('setIcon', {
        'iconKey': iconKey,
      });
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('Native setIcon($iconKey) failed: ${e.message}');
      return false;
    }
  }

  @visibleForTesting
  void resetForTesting() {
    _initialized = false;
    _nativeSupported = false;
    currentLogoState.value = WeatherLogoState.partlyCloudy;
    selectedIconKey.value = defaultIconKey;
    autoReactiveEnabled.value = false;
  }
}
