import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_gpt/core/api/weather_api_client.dart';
import 'package:weather_gpt/core/api/weather_news_feed.dart';
import 'package:weather_gpt/features/news/screens/news_screen.dart';

const _report = {
  'id': 'NEWS-LIVE-rain',
  'title': 'Regional rainfall report',
  'source': 'Test publisher',
  'source_url': 'https://example.org/rain',
  'published_at': 1750200000,
  'category': 'ALERTS',
};

class _Client extends WeatherApiClient {
  final pending = <String, Completer<WeatherNewsFeed?>>{};

  @override
  Future<WeatherNewsFeed?> getWeatherNews({
    String category = 'ALL',
    String source = 'ALL',
    int limit = 15,
  }) => (pending[category] = Completer<WeatherNewsFeed?>()).future;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WeatherApiClient.forceOfflineMode = true;
  });
  tearDown(() => WeatherApiClient.forceOfflineMode = false);

  test('rejects invalid responses and drops unsafe links and duplicates', () {
    expect(
      WeatherNewsFeed.parse({'status': 'live', 'articles': 'bad'}),
      isNull,
    );
    for (final link in [
      'javascript:alert(1)',
      'https://user@host',
      'http://example.org',
      'https://',
    ]) {
      expect(WeatherNewsFeed.publisherLink(link), isNull);
    }
    expect(
      WeatherNewsFeed.parse({
        'status': 'live',
        'articles': [
          null,
          {'title': 'bad'},
        ],
      }),
      isNull,
    );
    final result = WeatherNewsFeed.parse({
      'status': 'partial',
      'articles': [
        null,
        _report,
        _report,
        {..._report, 'id': 'NEWS-IMD-2026-001'},
      ],
    })!;
    expect(result.status, FeedStatus.partial);
    expect(result.articles, [_report]);
  });

  testWidgets(
    'offline without valid saved reports never presents invented alerts',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'cached_news_ALL',
        jsonEncode([
          {..._report, 'id': 'NEWS-OFFLINE-001'},
          {..._report, 'id': 'NEWS-IMD-2026-001'},
        ]),
      );
      await tester.pumpWidget(const MaterialApp(home: NewsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Weather & Agro Bulletins'), findsOneWidget);
      expect(find.text('All Sources'), findsNothing);
      expect(find.text('All Updates'), findsOneWidget);
      expect(find.text('Krishi & Sowing'), findsOneWidget);
      expect(find.text('Cyclones & Squalls'), findsOneWidget);
      expect(find.text('No bulletins available offline'), findsOneWidget);
      expect(find.text('Regional rainfall report'), findsNothing);
      expect(find.textContaining('Cyclone Alert'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('No bulletins available offline'), findsOneWidget);
    },
  );

  testWidgets('filters saved reports when a category cache is damaged', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cached_news_ALERTS', '{');
    await prefs.setString(
      'cached_news_ALL',
      jsonEncode([
        _report,
        {
          ..._report,
          'id': 'another',
          'title': 'Crop update',
          'category': 'AGRICULTURE',
        },
      ]),
    );
    await tester.pumpWidget(const MaterialApp(home: NewsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Crop update'), findsOneWidget);
    await tester.tap(find.text('Disaster Alerts'));
    await tester.pumpAndSettle();
    expect(find.text('Crop update'), findsNothing);
    expect(find.text('Regional rainfall report'), findsOneWidget);
    expect(find.text('Read original'), findsOneWidget);
  });

  testWidgets('a late response never replaces a more recent category', (
    tester,
  ) async {
    final client = _Client();
    WeatherApiClient.forceOfflineMode = false;
    await tester.pumpWidget(MaterialApp(home: NewsScreen(apiClient: client)));
    await tester.tap(find.text('Disaster Alerts'));
    client.pending['ALERTS']!.complete(
      const WeatherNewsFeed(FeedStatus.partial, [_report]),
    );
    await tester.pumpAndSettle();
    client.pending['ALL']!.complete(const WeatherNewsFeed(FeedStatus.live, []));
    await tester.pumpAndSettle();
    expect(find.text('Some publishers are unavailable'), findsOneWidget);
    expect(find.text('Regional rainfall report'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('cached_news_ALERTS'), contains('NEWS-LIVE-rain'));
    expect(prefs.getString('cached_news_ALL'), isNull);
  });

  testWidgets(
    'failed refresh uses saved articles and stale data cannot overwrite them',
    (tester) async {
      final client = _Client();
      WeatherApiClient.forceOfflineMode = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cached_news_ALL', jsonEncode([_report]));
      await tester.pumpWidget(MaterialApp(home: NewsScreen(apiClient: client)));
      client.pending['ALL']!.complete(null);
      await tester.pumpAndSettle();
      expect(
        find.text('Refresh failed · Showing saved bulletins'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Refresh bulletins'));
      client.pending['ALL']!.complete(
        WeatherNewsFeed(FeedStatus.stale, [
          {..._report, 'title': 'Older report'},
        ]),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Showing earlier reports · Refresh delayed'),
        findsOneWidget,
      );
      expect(find.text('Older report'), findsOneWidget);
      expect(
        prefs.getString('cached_news_ALL'),
        isNot(contains('Older report')),
      );
    },
  );
}
