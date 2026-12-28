import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_gpt/core/api/weather_api_client.dart';
import 'package:weather_gpt/features/chat/screens/chat_screen.dart';
import 'package:weather_gpt/features/chat/widgets/weather_card_bubble.dart';
import 'package:weather_gpt/features/chat/widgets/weather_composer.dart';
import 'package:weather_gpt/main.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WeatherApiClient.setForceOfflineMode(true);
  });
  tearDown(() => WeatherApiClient.setForceOfflineMode(false));

  testWidgets('Search focuses the composer and incognito carries into chat', (
    tester,
  ) async {
    await tester.pumpWidget(const WeatherGptApp());
    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byTooltip('Start incognito chat'));
    await tester.pumpAndSettle();
    expect(find.text('Incognito mode'), findsOneWidget);
    expect(find.byTooltip('Voice assistant'), findsNothing);
    expect(find.byTooltip('Ask by voice'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '  Will it rain?  ');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    await tester.pumpAndSettle();
    final chat = tester.widget<ChatScreen>(find.byType(ChatScreen));
    expect(chat.initialQuery, 'Will it rain?');
    expect(chat.isIncognito, isTrue);
    expect(find.text('Ask a follow-up…'), findsOneWidget);
  });

  testWidgets('home suggestion starts a weather conversation', (tester) async {
    await tester.pumpWidget(const WeatherGptApp());
    const question = 'How is the air quality today?';
    await tester.tap(find.text(question));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      tester.widget<ChatScreen>(find.byType(ChatScreen)).initialQuery,
      question,
    );
  });

  testWidgets('keyboard keeps the question and send action on a small phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const WeatherGptApp());
    await tester.enterText(
      find.byType(TextField),
      'Will it rain in Bengaluru tomorrow?',
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.byTooltip('Send message').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Weather bulletins').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact composer sends keyboard and sheet prompts once', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final sent = <String>[];
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeatherComposer(controller: controller, onSend: sent.add),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    expect(sent, isEmpty);
    await tester.enterText(find.byType(TextField), '  Forecast for Friday  ');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Explore questions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Will it rain this evening?'));
    await tester.pumpAndSettle();
    expect(sent, ['Forecast for Friday', 'Will it rain this evening?']);
  });

  testWidgets(
    'small forecast card handles partial data without invented readings',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: WeatherCardBubble(
                weatherData: {
                  'temperature': 12,
                  'location_name': 'Leh',
                  'is_day': 0,
                  'hourly': [
                    {'time': 'Now', 'temp': 12, 'weather_code': 0},
                  ],
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('12°C'), findsOneWidget);
      expect(find.textContaining('Humidity'), findsNothing);
      expect(find.textContaining('AQI'), findsNothing);
      expect(find.byTooltip('Share Weather Report'), findsNothing);
    },
  );
}
