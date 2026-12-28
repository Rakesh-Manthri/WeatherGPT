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
import 'features/chat/widgets/chat_style.dart';
import 'features/chat/widgets/weather_composer.dart';
import 'features/chat/widgets/weather_prompts.dart';
import 'core/localization/locale_service.dart';
import 'core/api/weather_api_client.dart';
import 'core/ai/offline_edge_ai_service.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'core/cache/local_chat_store.dart';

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

class _WeatherGptScreenState extends State<WeatherGptScreen> {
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
    _pageController = PageController(initialPage: 1);
  }

  @override
  void dispose() {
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
      backgroundColor: const Color(0xFFF7F7F7),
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
      data: ChatStyle.theme(context),
      child: Material(
        color: ChatStyle.paper,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      tooltip: 'History and profile',
                      icon: const Icon(Icons.menu_rounded),
                      onPressed: () => _goToPage(0),
                    ),
                    IconButton(
                      tooltip: _isIncognito
                          ? 'Turn off incognito'
                          : 'Start incognito chat',
                      isSelected: _isIncognito,
                      icon: const Icon(Icons.visibility_off_outlined),
                      selectedIcon: const Icon(
                        Icons.visibility_rounded,
                        color: ChatStyle.teal,
                      ),
                      onPressed: () =>
                          setState(() => _isIncognito = !_isIncognito),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildAskPanel(typing)),
              if (!typing) _buildNavigation(context),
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
                          color: ChatStyle.teal,
                        )
                      else
                        const WeatherMark(),
                      const SizedBox(height: 12),
                    ],
                    if (!typing || constraints.maxHeight >= 260) ...[
                      Text(
                        _isIncognito ? 'Incognito mode' : 'Weather GPT',
                        textAlign: TextAlign.center,
                        style: compact || _isIncognito
                            ? ChatStyle.title.copyWith(
                                fontSize: 32,
                                letterSpacing: -1.5,
                              )
                            : ChatStyle.title,
                      ),
                      if (_isIncognito) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'This chat won’t appear in your history.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: ChatStyle.muted),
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
                            color: ChatStyle.line,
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

  Widget _buildNavigation(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: ChatStyle.line)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Row(
            children: [
              _Destination(
                'Ask',
                Icons.search_rounded,
                _inputFocus.requestFocus,
                active: true,
              ),
              _Destination(
                'Weather',
                Icons.wb_sunny_outlined,
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const LiveWeatherScreen()),
                ),
              ),
              _Destination(
                'Map',
                Icons.landscape_rounded,
                () => setState(() => _showMap = true),
              ),
              _Destination('News', Icons.article_outlined, () => _goToPage(2)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Destination extends StatelessWidget {
  const _Destination(this.title, this.icon, this.onTap, {this.active = false});
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? ChatStyle.teal : ChatStyle.muted;
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
