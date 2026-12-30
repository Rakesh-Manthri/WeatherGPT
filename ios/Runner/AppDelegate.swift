import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let iconChannelName = "com.example.weather_gpt/app_icon"

  private let iconMap: [String: String] = [
    "partly_cloudy": "WeatherIconPartlyCloudy",
    "sunny": "WeatherIconSunny",
    "overcast": "WeatherIconOvercast",
    "rainy": "WeatherIconRainy",
    "thunderstorm": "WeatherIconThunderstorm",
    "snowfall": "WeatherIconSnowfall",
    "foggy": "WeatherIconFoggy",
    "windy": "WeatherIconWindy",
    "clear_night": "WeatherIconClearNight",
    "rainy_night": "WeatherIconRainyNight",
    "heatwave": "WeatherIconHeatwave",
    "sunset": "WeatherIconSunset",
  ]

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: iconChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "isSupported":
        result(UIApplication.shared.supportsAlternateIcons)
      case "getCurrentIcon":
        let currentName = UIApplication.shared.alternateIconName
        if let name = currentName,
           let matchedKey = self.iconMap.first(where: { $0.value == name })?.key {
          result(matchedKey)
        } else {
          result("default")
        }
      case "setIcon":
        guard UIApplication.shared.supportsAlternateIcons else {
          result(false)
          return
        }
        guard let args = call.arguments as? [String: Any],
              let iconKey = args["iconKey"] as? String else {
          result(
            FlutterError(
              code: "INVALID_ICON",
              message: "Missing iconKey argument",
              details: nil
            )
          )
          return
        }
        let targetName: String?
        if iconKey == "default" {
          targetName = nil
        } else if let mapped = self.iconMap[iconKey] {
          targetName = mapped
        } else {
          result(
            FlutterError(
              code: "INVALID_ICON",
              message: "Unsupported icon key: \(iconKey)",
              details: nil
            )
          )
          return
        }
        if UIApplication.shared.alternateIconName == targetName {
          result(false)
          return
        }
        // iOS shows a mandatory system confirmation dialog on manual icon swaps.
        DispatchQueue.main.async {
          UIApplication.shared.setAlternateIconName(targetName) { error in
            if let error = error {
              result(
                FlutterError(
                  code: "SWITCH_FAILED",
                  message: error.localizedDescription,
                  details: nil
                )
              )
            } else {
              result(true)
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
