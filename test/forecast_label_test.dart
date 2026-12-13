import 'package:flutter_test/flutter_test.dart';
import 'package:weather_gpt/core/api/forecast_label.dart';

void main() {
  test('cached estimates and simulations keep their status', () {
    expect(
      forecastLabel({'data_status': 'simulated', 'is_cached': true}),
      'Cached · Demo simulation',
    );
    expect(
      forecastLabel({'is_simulated_fallback': true}),
      'Climatological estimate',
    );
    expect(
      forecastLabel({'is_weathernext_primary': true}),
      'Forecast source unverified',
    );
    final label = forecastLabel({
      'data_source': 'Open-Meteo',
      'data_status': 'forecast',
      'retrieved_at': '2026-01-01T08:30:00+05:30',
    });
    expect(label, 'Open-Meteo forecast · Retrieved 2026-01-01 03:00 UTC');
  });
}
