enum FeedStatus { live, partial, stale, saved, unavailable }

class WeatherNewsFeed {
  const WeatherNewsFeed(this.status, this.articles);
  final FeedStatus status;
  final List<Map<String, dynamic>> articles;

  static Uri? publisherLink(Object? value) {
    if (value is! String || value.contains(RegExp(r'[\s\\]'))) return null;
    final uri = Uri.tryParse(value);
    return uri != null &&
            uri.isScheme('https') &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty &&
            uri.port == 443
        ? uri
        : null;
  }

  // Early releases persisted both server-generated and in-app sample headlines.
  static bool isReport(Map<String, dynamic> article) {
    final id = article['id'];
    final title = article['title'];
    return id is String &&
        id.isNotEmpty &&
        (!id.startsWith('NEWS-') || id.startsWith('NEWS-LIVE-')) &&
        title is String &&
        title.trim().isNotEmpty;
  }

  static WeatherNewsFeed? parse(Object? data) {
    if (data is! Map || data['articles'] is! List) return null;
    final status = switch (data['status']) {
      'live' => FeedStatus.live,
      'partial' => FeedStatus.partial,
      'stale' => FeedStatus.stale,
      _ => null,
    };
    if (status == null) return null;
    final rows = data['articles'] as List;
    final ids = <String>{};
    final reports = rows
        .whereType<Map<String, dynamic>>()
        .where(
          (item) =>
              isReport(item) &&
              publisherLink(item['source_url']) != null &&
              item['published_at'] is int &&
              ids.add(item['id'] as String),
        )
        .toList();
    if (reports.isEmpty && rows.isNotEmpty) return null;
    return WeatherNewsFeed(status, reports);
  }
}
