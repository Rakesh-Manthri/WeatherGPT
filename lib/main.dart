import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'features/chat/screens/chat_screen.dart';
import 'features/profile/screens/profile_screen.dart';
import 'features/news/screens/news_screen.dart';
import 'features/voice/screens/voice_assistant_screen.dart';
import 'features/map/screens/map_screen.dart';
import 'features/weather/screens/live_weather_screen.dart';
import 'core/ui/weather_style.dart';
import 'core/ui/weather_navigation.dart';
import 'core/ui/adaptive_weather_logo.dart';
import 'core/ui/dynamic_app_icon_service.dart';
import 'features/chat/widgets/weather_composer.dart';
import 'features/chat/widgets/weather_prompts.dart';
import 'core/localization/locale_service.dart';
import 'core/api/weather_api_client.dart';
import 'core/ai/offline_edge_ai_service.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'core/cache/local_chat_store.dart';
import 'core/cache/offline_weather_cache.dart';

import 'core/api/supabase_guard.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final family in ['DMSans', 'SourceSerif4']) {
      final license = await rootBundle.loadString(
        'assets/fonts/$family-OFL.txt',
      );
      yield LicenseEntryWithLineBreaks([family], license);
    }
  });

  try {
    await dotenv.load(fileName: ".env");
  } catch (e) {
    debugPrint("Optional .env file not loaded: $e");
  }

  try {
    await Hive.initFlutter();
    await LocalChatStore.init();
  } catch (e) {
    debugPrint("Failed to initialize local Hive store: $e");
  }

  try {
    final supabaseUrl = dotenv.isInitialized
        ? dotenv.env['SUPABASE_URL']
        : null;
    final supabaseKey = dotenv.isInitialized
        ? dotenv.env['SUPABASE_ANON_KEY']
        : null;
    if (SupabaseGuard.isConfiguredUrl(supabaseUrl) &&
        SupabaseGuard.isConfiguredKey(supabaseKey)) {
      await Supabase.initialize(
        url: supabaseUrl!.trim(),
        publishableKey: supabaseKey!.trim(),
      );
    } else {
      debugPrint(
        "Supabase credentials not configured; running in local/offline mode.",
      );
    }
  } catch (e) {
    debugPrint("Failed to initialize Supabase: $e");
  }

  try {
    await LocaleService.init();
  } catch (e) {
    debugPrint("Failed to initialize LocaleService: $e");
  }

  try {
    await WeatherApiClient.loadOfflinePreference();
    await WeatherApiClient.loadProviderPreference();
  } catch (e) {
    debugPrint("Failed to load WeatherApiClient preferences: $e");
  }

  try {
    final cachedTelemetry = await OfflineWeatherCache.instance
        .getCachedTelemetry(provider: WeatherApiClient.primaryProvider);
    await DynamicAppIconService.instance.init(cachedTelemetry: cachedTelemetry);
  } catch (e) {
    debugPrint("Failed to initialize DynamicAppIconService: $e");
  }

  try {
    await OfflineEdgeAiService.instance.init();
  } catch (e) {
    debugPrint("Failed to initialize OfflineEdgeAiService: $e");
  }

  runApp(const WeatherGptApp());
}

class AppScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class WeatherGptApp extends StatelessWidget {
  const WeatherGptApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Weather GPT',
      scrollBehavior: AppScrollBehavior(),
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFFF7F7F7),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1C1C1E),
          surface: const Color(0xFFF7F7F7),
        ),
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {
            TargetPlatform.android: const CupertinoPageTransitionsBuilder(),
            TargetPlatform.iOS: const CupertinoPageTransitionsBuilder(),
            TargetPlatform.windows: const CupertinoPageTransitionsBuilder(),
          },
        ),
        useMaterial3: true,
      ),
      home: const WeatherGptScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class WeatherGptScreen extends StatefulWidget {
  const WeatherGptScreen({super.key});

  @override
  State<WeatherGptScreen> createState() => _WeatherGptScreenState();
}

class _WeatherGptScreenState extends State<WeatherGptScreen>
    with WidgetsBindingObserver {
  bool _showMap = false;
  final _inputFocus = FocusNode();
  bool _isIncognito = false;
  final TextEditingController _inputController = TextEditingController();
  late final PageController _pageController;
  final GlobalKey<ProfileScreenState> _profileKey =
      GlobalKey<ProfileScreenState>();
  int _currentPage = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageController = PageController(initialPage: 1);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      DynamicAppIconService.instance.onAppBackgrounded();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _inputFocus.dispose();
    _pageController.dispose();
    _inputController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    _inputFocus.unfocus();
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WeatherStyle.paper,
      body: PopScope(
        canPop: _currentPage == 1 && !_showMap,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          if (_showMap) {
            setState(() => _showMap = false);
          } else if (_currentPage != 1) {
            _goToPage(1);
          }
        },
        child: PageView(
          controller: _pageController,
          physics: _showMap
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(parent: PageScrollPhysics()),
          onPageChanged: (index) {
            FocusScope.of(context).unfocus();
            setState(() {
              _currentPage = index;
            });
            if (index == 0) {
              _profileKey.currentState?.refreshHistory();
            }
          },
          children: [
            // Page 0: Profile Screen (slides slowly from left)
            ProfileScreen(key: _profileKey, onBack: () => _goToPage(1)),

            // Page 1: Main Home Screen
            _buildHomeScreen(context),

            // Page 2: News Screen (slides slowly from right)
            NewsScreen(onBack: () => _goToPage(1)),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeScreen(BuildContext context) {
    if (_showMap) {
      return MapScreen(
        onBackToChat: () {
          setState(() {
            _showMap = false;
          });
        },
      );
    }

    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Theme(
      data: WeatherStyle.theme(context),
      child: Material(
        color: WeatherStyle.paper,
        child: SafeArea(
          child: Column(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: WeatherTopBar(
                  leading: TopBarButton(
                    tooltip: 'History and profile',
                    icon: Icons.person_outline_rounded,
                    onPressed: () => _goToPage(0),
                  ),
                  middle: WeatherModeSwitch(
                    search: true,
                    onConversation: _inputFocus.requestFocus,
                    onMap: () {
                      _inputFocus.unfocus();
                      setState(() => _showMap = true);
                    },
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TopBarButton(
                        tooltip: 'Live weather',
                        icon: Icons.wb_sunny_outlined,
                        onPressed: () {
                          _inputFocus.unfocus();
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const LiveWeatherScreen(),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 6),
                      TopBarButton(
                        tooltip: 'Weather bulletins',
                        icon: Icons.article_outlined,
                        onPressed: () => _goToPage(2),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(child: _buildAskPanel(typing)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAskPanel(bool typing) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 430;
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 680),
                padding: EdgeInsets.fromLTRB(20, 14, 20, compact ? 14 : 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!compact) ...[
                      if (_isIncognito)
                        const Icon(
                          Icons.visibility_off_outlined,
                          size: 50,
                          color: WeatherStyle.teal,
                        )
                      else
                        ValueListenableBuilder<WeatherLogoState>(
                          valueListenable:
                              DynamicAppIconService.instance.currentLogoState,
                          builder: (context, logoState, _) =>
                              AdaptiveWeatherLogo(
                                state: logoState,
                                size: 62,
                              ),
                        ),
                      const SizedBox(height: 14),
                    ],
                    if (!typing || constraints.maxHeight >= 260) ...[
                      Text(
                        _isIncognito ? 'Incognito mode' : 'Weather GPT',
                        textAlign: TextAlign.center,
                        style: compact || _isIncognito
                            ? WeatherStyle.title.copyWith(
                                fontSize: 32,
                                letterSpacing: -1.5,
                              )
                            : WeatherStyle.title,
                      ),
                      if (_isIncognito) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'This chat won’t appear in your history.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: WeatherStyle.muted),
                        ),
                      ],
                      SizedBox(height: compact ? 14 : 32),
                    ],
                    WeatherComposer(
                      key: const ValueKey('ask-composer'),
                      compact: compact,
                      controller: _inputController,
                      focusNode: _inputFocus,
                      onSend: _startChat,
                      incognito: _isIncognito,
                      onToggleIncognito: () =>
                          setState(() => _isIncognito = !_isIncognito),
                      onVoice: _isIncognito
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const VoiceAssistantScreen(),
                              ),
                            ),
                    ),
                    if (!typing) ...[
                      const SizedBox(height: 24),
                      for (var index = 0; index < 3; index++) ...[
                        if (index != 0)
                          const Divider(
                            color: WeatherStyle.line,
                            height: 1,
                            indent: 40,
                            endIndent: 6,
                          ),
                        PromptRow(
                          prompt: weatherPrompts[index],
                          onTap: () =>
                              _startChat(weatherPrompts[index].question),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _startChat(String query) {
    _inputFocus.unfocus();
    _inputController.clear();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ChatScreen(initialQuery: query, isIncognito: _isIncognito),
      ),
    );
  }
}
