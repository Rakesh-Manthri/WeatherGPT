import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weather_gpt/core/api/weather_api_client.dart';
import 'package:weather_gpt/features/chat/widgets/activity_chips_bar.dart';
import 'package:weather_gpt/features/weather/screens/run_planner_screen.dart';

class _PlannerClient extends WeatherApiClient {
  Map<String, dynamic>? submitted;

  @override
  Future<Map<String, dynamic>> planRun(Map<String, dynamic> request) async {
    submitted = request;
    return {
      'location_name': 'Hyderabad',
      'date': '2026-01-03',
      'timezone': 'Asia/Kolkata',
      'source': 'Open-Meteo',
      'message': 'One match',
      'retrieved_at': '2026-01-02T23:00:00+00:00',
      'complete_windows': 52,
      'candidate_windows': 58,
      'windows': [
        {
          'start': '2026-01-03T06:00:00+05:30',
          'end': '2026-01-03T06:45:00+05:30',
          'sample_times': [
            '2026-01-03T06:00:00+05:30',
            '2026-01-03T07:00:00+05:30',
          ],
          'peaks': {'heat_c': 26, 'rain_pct': 20, 'wind_kmh': 9, 'us_aqi': 98},
          'limiting_factor': 'us_aqi',
        },
      ],
    };
  }
}

void main() {
  testWidgets('planner shows local hour evidence and clears it after an edit', (
    tester,
  ) async {
    final api = _PlannerClient();
    await tester.pumpWidget(
      MaterialApp(
        home: RunPlannerScreen(api: api, place: 'Hyderabad'),
      ),
    );
    final submit = find.text('Find running windows');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(api.submitted?['place'], 'Hyderabad');
    expect(api.submitted?['day'], 'tomorrow');
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.textContaining('06:00–06:45'), findsOneWidget);
    expect(
      find.textContaining('Hourly samples at 06:00, 07:00'),
      findsOneWidget,
    );
    expect(find.textContaining('52 of 58'), findsOneWidget);
    expect(
      find.textContaining('Retrieved 2026-01-02 23:00 UTC'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextFormField).last, '75');
    await tester.pumpAndSettle();
    expect(find.textContaining('Best window'), findsNothing);
  });

  testWidgets('chat planner validates limits and refuses offline forecasts', (
    tester,
  ) async {
    final previous = WeatherApiClient.forceOfflineMode;
    WeatherApiClient.forceOfflineMode = true;
    addTearDown(() => WeatherApiClient.forceOfflineMode = previous);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityChipsBar(
            onChipSelected: (_) => fail('Unexpected chat'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('45-minute run planner'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Hyderabad');
    await tester.tap(find.text('Today'));
    final rain = find.byType(TextFormField).at(1);
    final submit = find.text('Find running windows');
    await tester.enterText(rain, '101');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Enter a value from 0 to 100'), findsOneWidget);
    await tester.enterText(rain, '20');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('fresh hourly forecast'), findsOneWidget);
    expect(find.textContaining('Best window'), findsNothing);
  });
}
