String forecastLabel(Map<String, dynamic> data) {
  final source = data['data_source']?.toString();
  final status = data['data_status'];
  final description = switch (status) {
    'simulated' => source == null ? 'Demo simulation' : 'Demo · $source',
    'estimated' => 'Climatological estimate',
    'forecast' => '${source ?? 'Provider'} forecast',
    _ when data['is_simulated_fallback'] == true => 'Climatological estimate',
    _ => 'Forecast source unverified',
  };
  final retrieved = DateTime.tryParse(
    data['retrieved_at']?.toString() ?? '',
  )?.toUtc();
  final parts = [
    if (data['is_cached'] == true) 'Cached',
    description,
    if (status == 'forecast' && data['hourly_status'] == 'estimated')
      'estimated hourly outlook',
    if (retrieved != null)
      'Retrieved ${retrieved.toString().substring(0, 16)} UTC',
    if (data['valid_at'] != null && data['timezone'] != null)
      'Valid ${data['valid_at'].toString().replaceFirst('T', ' ')} ${data['timezone']}',
  ];
  return parts.join(' · ');
}
