import 'package:flutter/material.dart';

import '../../../core/api/weather_api_client.dart';
import '../../../core/location/location_service.dart';

class RunPlannerScreen extends StatefulWidget {
  const RunPlannerScreen({
    super.key,
    this.place = '',
    this.lat,
    this.lon,
    this.api,
  });

  final WeatherApiClient? api;
  final String place;
  final double? lat;
  final double? lon;

  @override
  State<RunPlannerScreen> createState() => _RunPlannerScreenState();
}

class _RunPlannerScreenState extends State<RunPlannerScreen> {
  late final _api = widget.api ?? WeatherApiClient();
  final _form = GlobalKey<FormState>();
  late final _place = TextEditingController(text: widget.place);
  final _limits = {
    'max_rain_pct': 30.0,
    'max_heat_c': 28.0,
    'max_wind_kmh': 25.0,
    'max_aqi': 100.0,
  };
  String _day = 'tomorrow';
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _result;

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  Future<void> _plan() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    try {
      final name = _place.text.trim();
      final request = <String, dynamic>{'day': _day, ..._limits};
      if (WeatherApiClient.forceOfflineMode) {
        throw const FormatException(
          'The planner needs a fresh hourly forecast. Turn off forced offline mode to continue.',
        );
      }
      if (name == widget.place && widget.lat != null && widget.lon != null) {
        request.addAll({'lat': widget.lat, 'lon': widget.lon});
      } else if (name.isNotEmpty) {
        request['place'] = name;
      } else {
        final gps = await LocationService.getCurrentPosition().timeout(
          const Duration(seconds: 8),
          onTimeout: () => null,
        );
        if (gps == null) {
          throw const FormatException('Enter a city or allow location access.');
        }
        request.addAll({'lat': gps.latitude, 'lon': gps.longitude});
      }
      final result = await _api.planRun(request);
      if (mounted) setState(() => _result = result);
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Unable to check this location. Try entering a city.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _limit(String key, String label, double min, double max) {
    return TextFormField(
      initialValue: _limits[key]!.toStringAsFixed(0),
      enabled: !_loading,
      decoration: InputDecoration(labelText: label),
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      onChanged: (value) {
        final n = double.tryParse(value);
        if (n != null) _limits[key] = n;
        setState(() => _result = null);
      },
      validator: (value) {
        final n = double.tryParse(value ?? '');
        return n == null || !n.isFinite || n < min || n > max
            ? 'Enter a value from ${min.round()} to ${max.round()}'
            : null;
      },
    );
  }

  List<Widget> _results(Map<String, dynamic> result) {
    final windows = result['windows'] as List;
    const factors = {
      'heat_c': 'feels-like temperature',
      'rain_pct': 'rain probability',
      'wind_kmh': 'wind speed',
      'us_aqi': 'air quality',
    };
    return [
      Text(
        result['location_name'] as String,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (result['date'] != null)
        Text("${result['date']} · ${result['timezone']}"),
      Text(result['message'] as String),
      for (final (i, window) in windows.indexed)
        Card(
          child: ListTile(
            title: Text(
              "${i == 0 ? 'Best window' : 'Runner-up'} · ${window['start'].substring(11, 16)}–${window['end'].substring(11, 16)}",
            ),
            subtitle: Text(
              "Feels like ${window['peaks']['heat_c']} °C · Rain ${window['peaks']['rain_pct']}%\n"
              "Wind ${window['peaks']['wind_kmh']} km/h · US AQI ${window['peaks']['us_aqi']}\n"
              "Closest to your limit: ${factors[window['limiting_factor']]}\n"
              "Hourly samples at ${(window['sample_times'] as List).map((t) => t.substring(11, 16)).join(', ')}",
            ),
          ),
        ),
      if (result['complete_windows'] != null)
        Text(
          "${result['complete_windows']} of ${result['candidate_windows']} candidate windows had complete hourly data.",
        ),
      Text(result['source'] as String),
      if (result['retrieved_at'] is String)
        Text(
          "Retrieved ${result['retrieved_at'].substring(0, 16).replaceFirst('T', ' ')} UTC",
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('45-minute run planner')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextFormField(
                controller: _place,
                enabled: !_loading,
                decoration: const InputDecoration(
                  labelText: 'City or district',
                  hintText: 'Leave blank for current location',
                ),
                onChanged: (_) => setState(() => _result = null),
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'today', label: Text('Today')),
                  ButtonSegment(value: 'tomorrow', label: Text('Tomorrow')),
                ],
                selected: {_day},
                onSelectionChanged: _loading
                    ? null
                    : (days) => setState(() {
                        _day = days.first;
                        _result = null;
                      }),
              ),
              const SizedBox(height: 12),
              const Text(
                'Search 06:00–21:00 in the selected location. Set your upper limits.',
              ),
              _limit('max_rain_pct', 'Rain probability (%)', 0, 100),
              _limit('max_heat_c', 'Feels-like temperature (°C)', -50, 60),
              _limit('max_wind_kmh', 'Wind speed (km/h)', 0, 200),
              _limit('max_aqi', 'US AQI', 0, 500),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _loading ? null : _plan,
                child: Text(
                  _loading
                      ? 'Checking hourly forecasts…'
                      : 'Find running windows',
                ),
              ),
              const SizedBox(height: 12),
              if (_error != null) Text(_error!),
              if (_result != null) ..._results(_result!),
            ],
          ),
        ),
      ),
    );
  }
}
