import 'dart:convert';
import 'dart:io';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weather_gpt/core/api/weather_api_client.dart';
import 'package:weather_gpt/core/api/weather_news_feed.dart';

void main() {
  test(
    'public news requests use only the configured backend and handle a 503',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        WeatherApiClient.forceOfflineMode = false;
        dotenv.clean();
      });
      final requests = <HttpRequest>[];
      server.listen((request) async {
        requests.add(request);
        request.response.headers.contentType = ContentType.json;
        if (requests.length == 1) {
          request.response.write(
            jsonEncode({
              'status': 'live',
              'articles': [
                {
                  'id': 'NEWS-LIVE-1',
                  'title': 'Rainfall update',
                  'source_url': 'https://example.org/rain',
                  'published_at': 1750200000,
                },
              ],
            }),
          );
        } else {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          request.response.write(
            '{"detail":"Weather news is temporarily unavailable"}',
          );
        }
        await request.response.close();
      });
      final origin = 'http://127.0.0.1:${server.port}';
      dotenv.loadFromString(envString: 'BACKEND_URL=$origin/api/');
      final api = WeatherApiClient();
      final result = await api.getWeatherNews(
        category: ' alerts ',
        source: 'global',
        limit: 100,
      );
      expect(result?.status, FeedStatus.live);
      expect(result?.articles.single['title'], 'Rainfall update');
      expect(requests.single.uri.path, '/api/news/weather');
      expect(requests.single.uri.queryParameters, {
        'category': 'ALERTS',
        'source': 'GLOBAL',
        'limit': '50',
      });
      expect(requests.single.headers.value('authorization'), isNull);
      dotenv.loadFromString(envString: 'RENDER_URL=$origin');
      expect(await api.getWeatherNews(), isNull);
      expect(requests.last.uri.path, '/api/news/weather');
      WeatherApiClient.forceOfflineMode = true;
      expect(await api.getWeatherNews(), isNull);
      expect(requests, hasLength(2));
    },
  );
}
