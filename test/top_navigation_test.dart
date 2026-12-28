import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_gpt/core/api/weather_api_client.dart';
import 'package:weather_gpt/core/cache/local_chat_store.dart';
import 'package:weather_gpt/features/chat/models/chat_message.dart';
import 'package:weather_gpt/features/news/screens/news_screen.dart';
import 'package:weather_gpt/features/profile/screens/profile_screen.dart';
import 'package:weather_gpt/features/weather/screens/live_weather_screen.dart';
import 'package:weather_gpt/main.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WeatherApiClient.setForceOfflineMode(true);
  });
  tearDown(() => WeatherApiClient.setForceOfflineMode(false));

  testWidgets(
    'all home destinations fit in one top row, even on a small phone',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const WeatherGptApp());
      final labels = [
        'History and profile',
        'Search',
        'Open weather map',
        'Live weather',
        'Weather bulletins',
      ];
      var x = 0.0;
      for (final label in labels) {
        final target = find.byTooltip(label).hitTestable();
        expect(target, findsOneWidget);
        final position = tester.getCenter(target);
        expect(position.dy, lessThan(64));
        expect(position.dx, greaterThan(x));
        x = position.dx;
      }
      for (final label in ['Ask', 'Weather', 'Map', 'News']) {
        expect(find.text(label), findsNothing);
      }

      await tester.enterText(find.byType(TextField), 'Weekend weather');
      for (final destination in [
        'History and profile',
        'Weather bulletins',
        'Open weather map',
      ]) {
        await tester.tap(find.byTooltip(destination));
        await tester.pumpAndSettle();
        if (destination == 'History and profile') {
          expect(find.byType(ProfileScreen), findsOneWidget);
          expect(find.text('Connected'), findsNothing);
          await tester.tap(find.text('Language'));
          await tester.pumpAndSettle();
          expect(find.text('Choose language'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        } else if (destination == 'Weather bulletins') {
          expect(find.byType(NewsScreen), findsOneWidget);
          expect(find.text('Offline · Sample bulletins only'), findsOneWidget);
        }
        await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Weekend weather'), findsOneWidget);
      }
    },
  );

  testWidgets('offline news prefers saved bulletins and reveals references', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'cached_news_ALL',
      jsonEncode([
        {
          'id': 'cached-article',
          'title': 'Saved monsoon report',
          'citations': ['Regional summary'],
        },
      ]),
    );
    await tester.pumpWidget(const MaterialApp(home: NewsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Offline · Showing saved bulletins'), findsOneWidget);
    expect(find.text('Saved monsoon report'), findsOneWidget);
    await tester.tap(find.text('1 reference'));
    await tester.pumpAndSettle();
    expect(find.text('Regional summary'), findsOneWidget);
    expect(prefs.getString('cached_news_ALL'), contains('cached-article'));
  });

  testWidgets('guest history supports searching titles and pinning locally', (
    tester,
  ) async {
    // In-memory boxes keep Hive writes on the widget test's event loop.
    await Hive.openBox('chat_sessions_box', bytes: Uint8List(0));
    await Hive.openBox('chat_messages_box', bytes: Uint8List(0));
    await LocalChatStore.init();
    await LocalChatStore.saveSession(sessionId: '1', title: 'Mumbai AQI');
    await LocalChatStore.saveMessages('2', [
      ChatMessage(
        text: 'Will it rain in Hyderabad?',
        isUser: true,
        timestamp: DateTime.now(),
      ),
    ]);
    addTearDown(() async {
      await Hive.close();
      LocalChatStore.resetForTesting();
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.enterText(find.byType(TextField), 'hyDERabad');
    await tester.pumpAndSettle();
    expect(find.text('Will it rain in Hyderabad?'), findsOneWidget);
    expect(find.text('Mumbai AQI'), findsNothing);
    await tester.tap(find.byTooltip('Chat options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin chat to top'));
    await tester.pumpAndSettle();
    expect(find.text('Pinned'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Mumbai AQI'), findsOneWidget);
    await LocalChatStore.appendMessage(
      '2',
      ChatMessage(text: 'Forecast', isUser: false, timestamp: DateTime.now()),
    );
    expect(LocalChatStore.getCachedSessions().first['is_pinned'], isTrue);
  });

  testWidgets('weather details fit a narrow phone and provide a way back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const WeatherGptApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute(
        builder: (_) => const LiveWeatherScreen(
          initialWeatherData: {
            'location_name': 'Bengaluru Central',
            'temperature': 28.0,
            'aqi': 108,
            'is_day': true,
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Chance of rain'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Chance of rain'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Ask weather...'), findsOneWidget);
  });
}
