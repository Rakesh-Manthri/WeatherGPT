import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../../../core/ui/weather_style.dart';
import 'weather_map_bubble.dart';
import '../services/weather_share_service.dart';
import '../../weather/screens/live_weather_screen.dart';

class WeatherCardBubble extends StatefulWidget {
  final Map<String, dynamic> weatherData;
  final void Function(double lat, double lon)? onViewMap;

  const WeatherCardBubble({
    super.key,
    required this.weatherData,
    this.onViewMap,
  });

  @override
  State<WeatherCardBubble> createState() => _WeatherCardBubbleState();
}

class _WeatherCardBubbleState extends State<WeatherCardBubble> {
  bool _showInlineMap = false;

  Widget _weatherIcon(Object? code, bool day, double size) {
    final (icon, color) = switch (code) {
      0 =>
        day
            ? (CupertinoIcons.sun_max_fill, const Color(0xFFE9A12B))
            : (CupertinoIcons.moon_fill, const Color(0xFF6577A6)),
      1 || 2 =>
        day
            ? (CupertinoIcons.cloud_sun_fill, const Color(0xFFE9A12B))
            : (CupertinoIcons.cloud_moon_fill, const Color(0xFF6577A6)),
      45 || 48 => (CupertinoIcons.cloud_fog_fill, WeatherStyle.muted),
      71 ||
      73 ||
      75 ||
      77 ||
      85 ||
      86 => (CupertinoIcons.snow, const Color(0xFF478CB1)),
      95 ||
      96 ||
      99 => (CupertinoIcons.cloud_bolt_fill, const Color(0xFF65629B)),
      num value when value >= 51 && value <= 82 => (
        CupertinoIcons.cloud_rain_fill,
        const Color(0xFF4181B7),
      ),
      _ => (CupertinoIcons.cloud_fill, const Color(0xFF78939E)),
    };
    return Icon(icon, size: size, color: color);
  }

  String _aqiLabel(num aqi) => switch (aqi) {
    <= 50 => 'Good',
    <= 100 => 'Moderate',
    <= 150 => 'Sensitive',
    <= 200 => 'Unhealthy',
    <= 300 => 'Very unhealthy',
    _ => 'Hazardous',
  };

  @override
  Widget build(BuildContext context) {
    final data = widget.weatherData;
    final location = data['location_name']?.toString() ?? 'Local weather';
    final lat = ((data['latitude'] ?? data['lat']) as num?)?.toDouble();
    final lon = ((data['longitude'] ?? data['lon']) as num?)?.toDouble();
    final day = data['is_day'] != false && data['is_day'] != 0;
    final aqi = data['aqi'];
    final hours = (data['hourly'] as List?)?.whereType<Map>().toList() ?? [];
    final spatial = data['spatial_downscaling'] as Map<String, dynamic>?;
    final details = [
      if (data['apparent_temperature'] != null)
        "Feels like ${data['apparent_temperature']}°",
      if (data['temp_max'] != null) "H: ${data['temp_max']}°",
      if (data['temp_min'] != null) "L: ${data['temp_min']}°",
    ];

    void openDashboard() {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LiveWeatherScreen(
            initialLat: lat,
            initialLon: lon,
            initialLocationName: location,
            initialWeatherData: data,
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFEDF7F4), Colors.white],
          stops: [0, .75],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFD7E6E0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: openDashboard,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    color: WeatherStyle.teal,
                    size: 18,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const Text(
                    'Details',
                    style: TextStyle(
                      fontSize: 13,
                      color: WeatherStyle.teal,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: WeatherStyle.teal,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          Text(
                            "${data['temperature'] ?? '–'}°C",
                            style: const TextStyle(
                              fontSize: 38,
                              letterSpacing: -1.8,
                              height: 1.25,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (data['condition'] != null)
                            Text(
                              data['condition'].toString(),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details.join('  ·  '),
                          style: const TextStyle(
                            color: WeatherStyle.muted,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ),
                _weatherIcon(data['weather_code'], day, 44),
              ],
            ),
          ),
          if (hours.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  for (var i = 0; i < hours.length; i++)
                    Container(
                      constraints: const BoxConstraints(minWidth: 55),
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 6,
                      ),
                      decoration: BoxDecoration(
                        color: i == 0 ? WeatherStyle.soft : null,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            hours[i]['time']?.toString() ?? '–',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: i == 0 ? WeatherStyle.teal : WeatherStyle.muted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          _weatherIcon(hours[i]['weather_code'], day, 19),
                          const SizedBox(height: 5),
                          Text(
                            "${hours[i]['temp'] ?? '–'}°",
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (data['humidity'] != null || aqi is num)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  if (data['humidity'] != null)
                    _metric(
                      Icons.water_drop_outlined,
                      "Humidity ${data['humidity']}%",
                    ),
                  if (aqi is num)
                    _metric(Icons.air_rounded, 'AQI $aqi · ${_aqiLabel(aqi)}'),
                ],
              ),
            ),
          if (spatial != null) _buildDownscalingStrip(spatial),
          if (_showInlineMap)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: WeatherMapBubble(
                weatherData: data,
                onExpandFullscreen: widget.onViewMap,
              ),
            ),
          const Divider(
            height: 20,
            color: WeatherStyle.line,
            indent: 14,
            endIndent: 14,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: WeatherStyle.teal,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: const TextStyle(
                      fontFamily: 'DM Sans',
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  onPressed: () =>
                      setState(() => _showInlineMap = !_showInlineMap),
                  icon: Icon(
                    _showInlineMap
                        ? Icons.layers_clear_rounded
                        : Icons.radar_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _showInlineMap ? 'Hide Radar Map' : 'Live Radar & Wind Map',
                  ),
                ),
                if (lat != null && lon != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.onViewMap != null)
                        IconButton(
                          tooltip: 'Open Fullscreen Map',
                          icon: const Icon(Icons.fullscreen_rounded, size: 22),
                          onPressed: () => widget.onViewMap!(lat, lon),
                        ),
                      IconButton(
                        tooltip: 'Share Weather Report',
                        icon: const Icon(Icons.share_outlined, size: 18),
                        onPressed: () =>
                            WeatherShareService.instance.showShareModal(
                              context,
                              weatherData: data,
                              locationName: location,
                              lat: lat,
                              lon: lon,
                            ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(IconData icon, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: WeatherStyle.teal, size: 16),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            value,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }

  Widget _buildDownscalingStrip(Map<String, dynamic> ds) {
    final zone = (ds['microclimate_zone'] ?? '1km Microclimate').toString();
    final netDelta = (ds['net_temperature_delta_c'] as num?)?.toDouble() ?? 0.0;
    final terrain = ds['terrain_profile'] as Map<String, dynamic>?;
    final adjustments = ds['adjustments'] as Map<String, dynamic>?;
    final elevM = (terrain?['local_elevation_m'] as num?)?.round();
    final districtBias =
        (adjustments?['district_orographic_bias_c'] as num?)?.toDouble() ?? 0.0;

    final deltaSign = netDelta >= 0 ? '+' : '';
    final deltaText = '$deltaSign${netDelta.toStringAsFixed(1)}°C local';
    final extraNote = districtBias.abs() >= 0.8
        ? ' • ${districtBias >= 0 ? '+' : ''}${districtBias.toStringAsFixed(1)}°C vs 25km'
        : '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: _metric(
        Icons.terrain_rounded,
        [
          if (elevM == null) zone else '$zone (${elevM}m)',
          if (ds['net_temperature_delta_c'] != null) '$deltaText$extraNote',
        ].join(' · '),
      ),
    );
  }
}
