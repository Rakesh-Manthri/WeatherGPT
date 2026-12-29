import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/api/weather_api_client.dart';
import '../../../core/api/weather_news_feed.dart';
import '../../../core/ui/weather_navigation.dart';
import '../../../core/ui/weather_style.dart';

class NewsScreen extends StatefulWidget {
  final VoidCallback? onBack;

  final WeatherApiClient? apiClient;

  const NewsScreen({super.key, this.onBack, this.apiClient});

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  late final _apiClient = widget.apiClient ?? WeatherApiClient();
  String _selectedCategory = 'ALL';
  bool _isLoading = true;
  List<Map<String, dynamic>> _articles = [];
  FeedStatus _feed = FeedStatus.live;
  int _request = 0;

  static const _categories = {
    'ALL': 'All Updates',
    'ALERTS': 'Disaster Alerts',
    'AGRICULTURE': 'Krishi & Sowing',
    'CYCLONE': 'Cyclones & Squalls',
    'MONSOON': 'Monsoon Surge',
    'CLIMATE': 'Weather & Climate',
  };

  @override
  void initState() {
    super.initState();
    _loadNews();
  }

  List<Map<String, dynamic>> _saved(SharedPreferences prefs, String category) {
    for (final key in {'cached_news_$category', 'cached_news_ALL'}) {
      try {
        final raw = jsonDecode(prefs.getString(key) ?? '[]');
        if (raw is! List) continue;
        final reports = raw
            .whereType<Map<String, dynamic>>()
            .where(WeatherNewsFeed.isReport)
            .where((item) => category == 'ALL' || item['category'] == category)
            .toList();
        if (reports.isNotEmpty) return reports;
      } on FormatException {
        // A damaged category cache can still fall back to the all-updates feed.
      }
    }
    return [];
  }

  Future<void> _loadNews() async {
    final request = ++_request;
    final category = _selectedCategory;
    setState(() => _isLoading = true);

    WeatherNewsFeed? result;
    try {
      result = await _apiClient.getWeatherNews(category: category, limit: 20);
    } catch (error) {
      debugPrint('Could not load bulletins: $error');
    }
    if (!mounted || request != _request) return;
    var items = result?.articles ?? <Map<String, dynamic>>[];
    var feed = result?.status ?? FeedStatus.unavailable;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || request != _request) return;
      if (feed == FeedStatus.live ||
          (feed == FeedStatus.partial && items.isNotEmpty)) {
        await prefs.setString('cached_news_$category', jsonEncode(items));
      } else if (items.isEmpty) {
        items = _saved(prefs, category);
        if (items.isNotEmpty) feed = FeedStatus.saved;
      }
    } catch (error) {
      debugPrint('Could not read or save bulletins: $error');
    }
    if (!mounted || request != _request) return;
    setState(() {
      _articles = items;
      _feed = feed;
      _isLoading = false;
    });
  }

  String get _notice => switch (_feed) {
    FeedStatus.saved =>
      WeatherApiClient.forceOfflineMode
          ? 'Offline · Showing saved bulletins'
          : 'Refresh failed · Showing saved bulletins',
    FeedStatus.partial => 'Some publishers are unavailable',
    FeedStatus.stale => 'Showing earlier reports · Refresh delayed',
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    return WeatherSection(
      title: 'Weather & Agro Bulletins',
      onBack: widget.onBack,
      action: TopBarButton(
        icon: Icons.refresh_rounded,
        tooltip: 'Refresh bulletins',
        onPressed: _loadNews,
      ),
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                for (final category in _categories.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(category.value),
                      selected: category.key == _selectedCategory,
                      showCheckmark: false,
                      backgroundColor: Colors.white,
                      selectedColor: WeatherStyle.teal,
                      side: BorderSide(
                        color: category.key == _selectedCategory
                            ? WeatherStyle.teal
                            : WeatherStyle.line,
                      ),
                      shape: const StadiumBorder(),
                      labelStyle: TextStyle(
                        color: category.key == _selectedCategory
                            ? Colors.white
                            : WeatherStyle.ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (selected) {
                        if (!selected) return;
                        _selectedCategory = category.key;
                        _loadNews();
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (!_isLoading && _notice.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Row(
                children: [
                  const Icon(
                    Icons.cloud_off_outlined,
                    color: WeatherStyle.muted,
                    size: 17,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _notice,
                      style: const TextStyle(
                        color: WeatherStyle.muted,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator.adaptive())
                : RefreshIndicator(
                    onRefresh: _loadNews,
                    child: ListView.separated(
                      key: ValueKey(_selectedCategory),
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _articles.isEmpty ? 1 : _articles.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 14),
                      itemBuilder: (context, index) {
                        if (_articles.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 56),
                            child: Column(
                              children: [
                                const Icon(
                                  Icons.feed_outlined,
                                  size: 38,
                                  color: WeatherStyle.teal,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _feed != FeedStatus.unavailable
                                      ? 'No reports in this category'
                                      : WeatherApiClient.forceOfflineMode
                                      ? 'No bulletins available offline'
                                      : 'Couldn’t reach the news service',
                                  textAlign: TextAlign.center,
                                ),
                                TextButton(
                                  onPressed: _loadNews,
                                  child: const Text('Try again'),
                                ),
                              ],
                            ),
                          );
                        }
                        final article = _articles[index];
                        return _WeatherNewsCard(
                          key: ValueKey(article['id'] ?? index),
                          article: article,
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _WeatherNewsCard extends StatelessWidget {
  final Map<String, dynamic> article;

  const _WeatherNewsCard({super.key, required this.article});

  String _formatTimeAgo(num epochSec) {
    final seconds =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 - epochSec.toInt();
    if (seconds < 60) return 'Just now';
    if (seconds < 3600) return '${seconds ~/ 60}m ago';
    if (seconds < 86400) return '${seconds ~/ 3600}h ago';
    return '${seconds ~/ 86400}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final severity = article['severity']?.toString().toUpperCase() ?? 'INFO';
    final color = switch (severity) {
      'CRITICAL' => const Color(0xFFB23224),
      'WARNING' => const Color(0xFF975010),
      'ADVISORY' => const Color(0xFF255FA0),
      _ => WeatherStyle.teal,
    };
    final citations = article['citations'] is List
        ? (article['citations'] as List)
              .whereType<String>()
              .where((ref) => ref != article['source'])
              .toList()
        : <String>[];
    final url = WeatherNewsFeed.publisherLink(article['source_url']);
    final published = article['published_at'];
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: WeatherStyle.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    severity,
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .5,
                    ),
                  ),
                ),
                if (article['region'] != null)
                  Text(
                    article['region'].toString(),
                    style: const TextStyle(
                      color: WeatherStyle.muted,
                      fontSize: 13,
                    ),
                  ),
                if (published is num)
                  Text(
                    _formatTimeAgo(published),
                    style: const TextStyle(
                      color: WeatherStyle.muted,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              article['title']?.toString() ?? 'Weather bulletin',
              style: WeatherStyle.title.copyWith(
                fontSize: 22,
                height: 1.17,
                letterSpacing: -.65,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (article['summary'] is String &&
                article['summary'].isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                article['summary'],
                style: const TextStyle(fontSize: 15, height: 1.45),
              ),
            ],
            if (article['source'] != null || citations.isNotEmpty) ...[
              const Divider(color: WeatherStyle.line, height: 26),
              if (article['source'] != null)
                Text(
                  article['source'].toString(),
                  style: const TextStyle(
                    color: WeatherStyle.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (url != null)
                TextButton.icon(
                  onPressed: () async {
                    try {
                      if (await launchUrl(
                        url,
                        mode: LaunchMode.externalApplication,
                      )) {
                        return;
                      }
                    } catch (_) {
                      // Devices without a browser may throw instead of returning false.
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Couldn’t open this report'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Read original'),
                ),
              if (citations.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  dense: true,
                  shape: const Border(),
                  minTileHeight: 42,
                  iconColor: WeatherStyle.teal,
                  collapsedIconColor: WeatherStyle.teal,
                  title: Text(
                    citations.length == 1
                        ? '1 reference'
                        : '${citations.length} references',
                    style: const TextStyle(
                      color: WeatherStyle.teal,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  expandedAlignment: Alignment.centerLeft,
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final reference in citations)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: SelectableText(
                          reference.toString(),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}
