import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/api/weather_api_client.dart';
import '../../../core/ai/offline_edge_ai_service.dart';
import '../../../core/cache/local_chat_store.dart';
import '../../../core/location/location_service.dart';
import '../../../core/localization/locale_service.dart';
import '../../../core/voice/speech_sanitizer.dart';
import '../models/chat_message.dart';
import '../widgets/message_bubble.dart';
import '../widgets/typing_indicator.dart';
import '../widgets/edge_ai_loading_indicator.dart';
import '../widgets/chat_style.dart';
import '../widgets/weather_composer.dart';
import '../../map/screens/map_screen.dart';

class ChatScreen extends StatefulWidget {
  final String initialQuery;
  final String? sessionId;
  final bool isIncognito;

  const ChatScreen({
    super.key,
    this.initialQuery = '',
    this.sessionId,
    this.isIncognito = false,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final List<ChatMessage> _messages = [];
  final ScrollController _scrollController = ScrollController();
  final WeatherApiClient _apiClient = WeatherApiClient();
  final FlutterTts _flutterTts = FlutterTts();

  bool _isTyping = false;
  String? _currentSessionId;
  int? _speakingMessageIndex;
  int _ttsToken = 0;
  bool _isOfflineCache = false;

  @override
  void initState() {
    super.initState();
    _currentSessionId = widget.sessionId;
    _initTts();
    _initChat();
  }

  Future<void> _initTts() async {
    try {
      await _flutterTts.awaitSpeakCompletion(true);
      await _flutterTts.setSpeechRate(0.48);
    } catch (e) {
      debugPrint('Chat TTS init warning: $e');
    }
  }

  @override
  void dispose() {
    _ttsToken++;
    _flutterTts.stop();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initChat() async {
    if (widget.initialQuery.isNotEmpty) {
      await _sendMessage(widget.initialQuery);
    } else {
      await _loadExistingMessages();
    }
  }

  User? _getSupabaseUser() {
    try {
      return Supabase.instance.client.auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureSession() async {
    // In incognito mode, do NOT create or persist a chat session in history
    if (widget.isIncognito) return;

    if (_currentSessionId != null && _currentSessionId!.isNotEmpty) return;

    final user = _getSupabaseUser();
    if (user != null) {
      try {
        final res = await Supabase.instance.client
            .from('chat_sessions')
            .insert({'user_id': user.id})
            .select('id')
            .single();
        _currentSessionId = res['id'] as String?;
      } catch (e) {
        debugPrint('Error creating chat session in Supabase: $e');
      }
    }

    _currentSessionId ??= const Uuid().v4();

    // Cache session metadata in Hive
    await LocalChatStore.saveSession(
      sessionId: _currentSessionId!,
      title: 'Weather Conversation',
      createdAt: DateTime.now(),
    );
  }

  Future<void> _saveMessageToDb(
    String content,
    String role, {
    Map<String, dynamic>? weatherData,
    ChatMessage? fullMessage,
  }) async {
    // In incognito mode, do NOT store messages in history
    if (widget.isIncognito) return;

    await _ensureSession();
    if (_currentSessionId == null) return;

    final msgToSave =
        fullMessage ??
        ChatMessage(
          text: content,
          isUser: role == 'user',
          timestamp: DateTime.now(),
          weatherData: weatherData,
        );

    // 1. Always write to Local Hive Cache (offline safe, preserves weatherData)
    await LocalChatStore.appendMessage(_currentSessionId!, msgToSave);

    // 2. Persist to Supabase if user is logged in and connection is alive
    try {
      final user = _getSupabaseUser();
      if (user != null) {
        final payload = <String, dynamic>{
          'session_id': _currentSessionId,
          'role': role,
          'content': content,
        };
        if (weatherData != null && weatherData.isNotEmpty) {
          payload['weather_data'] = weatherData;
        }
        await Supabase.instance.client.from('chat_messages').insert(payload);
      }
    } catch (e) {
      debugPrint(
        'Error saving message to Supabase (saved locally in Hive): $e',
      );
    }
  }

  Future<void> _loadExistingMessages() async {
    if (widget.isIncognito) return;
    if (_currentSessionId == null) return;

    // 1. Instantly display local cache if available (zero network delay)
    final localMsgs = LocalChatStore.getCachedMessages(_currentSessionId!);
    if (localMsgs.isNotEmpty && mounted) {
      setState(() {
        _messages.clear();
        _messages.addAll(localMsgs);
        _isOfflineCache = true;
      });
      _scrollToBottom();
    }

    // 2. Fetch fresh updates from Supabase in background
    try {
      final user = _getSupabaseUser();
      if (user != null) {
        final response = await Supabase.instance.client
            .from('chat_messages')
            .select()
            .eq('session_id', _currentSessionId!)
            .order('created_at', ascending: true);

        if (response.isNotEmpty) {
          final loaded = response
              .whereType<Map>()
              .map(
                (item) => ChatMessage.fromMap(Map<String, dynamic>.from(item)),
              )
              .toList();

          // Synchronize fresh messages into Hive
          await LocalChatStore.saveMessages(_currentSessionId!, loaded);

          if (mounted) {
            setState(() {
              _messages.clear();
              _messages.addAll(loaded);
              _isOfflineCache = false;
            });
            _scrollToBottom();
          }
        }
      }
    } catch (e) {
      debugPrint('Error syncing chat messages from Supabase: $e');
    }
  }

  bool _isMapIntent(String query) {
    final q = query.toLowerCase();
    return q.contains('map') ||
        q.contains('radar') ||
        q.contains('gis') ||
        q.contains('wind layer') ||
        q.contains('satellite layer') ||
        q.contains('precipitation cell') ||
        q.contains('నక్ష') ||
        q.contains('नक्शा');
  }

  Future<void> _sendMessage(String text) async {
    if (text.trim().isEmpty || _isTyping) return;

    final userMsg = ChatMessage(
      text: text,
      isUser: true,
      timestamp: DateTime.now(),
    );
    setState(() {
      _messages.add(userMsg);
      _isTyping = true;
    });
    _textController.clear();

    // Save user message to Hive & Supabase
    _saveMessageToDb(text, 'user', fullMessage: userMsg);
    _scrollToBottom();

    try {
      Position? position;
      try {
        position = await LocationService.getCurrentPosition().timeout(
          const Duration(seconds: 3),
          onTimeout: () => null,
        );
      } catch (_) {
        position = null;
      }

      final result = await _apiClient.getChatCompletionResult(
        text,
        lat: position?.latitude,
        lon: position?.longitude,
        sessionId: widget.isIncognito ? null : _currentSessionId,
        language: LocaleService.currentLanguage.englishName,
      );

      final isMapRequested = _isMapIntent(text);

      if (mounted) {
        final assistantMsg = ChatMessage(
          text: result.reply,
          isUser: false,
          timestamp: DateTime.now(),
          weatherData: result.weatherData,
          ttsText: result.ttsText,
          ttsLocale: result.ttsLocale,
          detectedLanguage: result.detectedLanguage,
          isOfflineEdgeAi: result.isOfflineEdgeAi,
          offlineCacheAge: result.offlineCacheAge,
          showMapBubble: isMapRequested,
        );

        setState(() {
          _isTyping = false;
          _messages.add(assistantMsg);
        });
        // Save assistant reply with weatherData to Hive & Supabase
        _saveMessageToDb(
          result.reply,
          'assistant',
          weatherData: result.weatherData,
          fullMessage: assistantMsg,
        );
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        final errorMsg = ChatMessage(
          text: "Connection Error: $e",
          isUser: false,
          timestamp: DateTime.now(),
        );
        setState(() {
          _isTyping = false;
          _messages.add(errorMsg);
        });
        _saveMessageToDb(errorMsg.text, 'assistant', fullMessage: errorMsg);
        _scrollToBottom();
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _copyMessage(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied to clipboard'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  void _editMessage(int index) {
    if (index >= _messages.length) return;
    final msg = _messages[index];
    _textController.text = msg.text;
    setState(() {
      // Remove this user message and any immediately subsequent assistant reply
      if (index + 1 < _messages.length && !_messages[index + 1].isUser) {
        _messages.removeAt(index + 1);
      }
      _messages.removeAt(index);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Editing message... modify below and tap send'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _retryMessage(int index) {
    if (_isTyping) return;
    // Find preceding user query
    String? queryToRetry;
    for (var i = index - 1; i >= 0; i--) {
      if (_messages[i].isUser) {
        queryToRetry = _messages[i].text;
        break;
      }
    }
    if (queryToRetry != null) {
      setState(() {
        if (index < _messages.length) {
          _messages.removeAt(index);
        }
      });
      _sendMessage(queryToRetry);
    }
  }

  Future<void> _toggleSpeakMessage(int index) async {
    if (_speakingMessageIndex == index) {
      _ttsToken++;
      await _flutterTts.stop();
      if (mounted) setState(() => _speakingMessageIndex = null);
      return;
    }

    final msg = _messages[index];
    final targetLang =
        LocaleService.resolveLanguage(msg.detectedLanguage) ??
        LocaleService.resolveLanguage(msg.ttsLocale) ??
        LocaleService.currentLanguage;
    final cleanText = (msg.ttsText != null && msg.ttsText!.trim().isNotEmpty)
        ? msg.ttsText!.trim()
        : SpeechSanitizer.cleanForSpeech(msg.text, language: targetLang);
    final chunks = SpeechSanitizer.chunkForTts(cleanText);
    if (chunks.isEmpty) return;

    final myToken = ++_ttsToken;
    await _flutterTts.stop();
    try {
      final avail = await _flutterTts.isLanguageAvailable(targetLang.ttsLocale);
      if (avail == true || avail == 1) {
        await _flutterTts.setLanguage(targetLang.ttsLocale);
      } else {
        await _flutterTts.setLanguage('en-IN');
      }
    } catch (_) {}

    if (mounted) setState(() => _speakingMessageIndex = index);

    for (final chunk in chunks) {
      if (!mounted || myToken != _ttsToken) return;
      await _flutterTts.speak(chunk);
    }

    if (mounted && myToken == _ttsToken) {
      setState(() => _speakingMessageIndex = null);
    }
  }

  void _openGisMapScreen([double? lat, double? lon, int? messageIndex]) {
    Map<String, dynamic>? weather;
    if (messageIndex != null &&
        messageIndex < _messages.length &&
        _messages[messageIndex].weatherData != null) {
      weather = _messages[messageIndex].weatherData;
    } else {
      for (final msg in _messages.reversed) {
        if (msg.weatherData != null && msg.weatherData!.isNotEmpty) {
          weather = msg.weatherData;
          break;
        }
      }
    }
    final targetLat = lat ?? (weather?['latitude'] as num?)?.toDouble();
    final targetLon = lon ?? (weather?['longitude'] as num?)?.toDouble();
    final locName = weather?['location_name']?.toString();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapScreen(
          initialLat: targetLat,
          initialLon: targetLon,
          locationName: locName,
          weatherData: weather,
        ),
      ),
    );
  }

  Widget _buildThread() {
    final offset = _isOfflineCache ? 1 : 0;
    return ListView.builder(
      controller: _scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      itemCount: _messages.isEmpty
          ? 1
          : offset + _messages.length + (_isTyping ? 1 : 0),
      itemBuilder: (context, index) {
        if (_messages.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 42),
            child: Column(
              children: [
                WeatherMark(size: 44),
                SizedBox(height: 18),
                Text(
                  'What’s on your mind?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 23,
                    fontFamily: 'Source Serif',
                    letterSpacing: -.8,
                  ),
                ),
              ],
            ),
          );
        }
        if (index < offset) {
          return const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              'Saved conversation',
              textAlign: TextAlign.center,
              style: TextStyle(color: ChatStyle.muted, fontSize: 13),
            ),
          );
        }
        final i = index - offset;
        if (i == _messages.length) {
          return ValueListenableBuilder<EdgeAiStatus>(
            valueListenable: OfflineEdgeAiService.instance.statusNotifier,
            builder: (context, status, _) => Align(
              alignment: Alignment.centerLeft,
              child: status == EdgeAiStatus.loading
                  ? const EdgeAiLoadingIndicator()
                  : const TypingIndicator(),
            ),
          );
        }
        return MessageBubble(
          key: ValueKey(_messages[i].id),
          message: _messages[i],
          isSpeaking: _speakingMessageIndex == i,
          onSpeakTap: () => _toggleSpeakMessage(i),
          onCopyTap: () => _copyMessage(_messages[i].text),
          onRetryTap: !_messages[i].isUser ? () => _retryMessage(i) : null,
          onEditTap: _messages[i].isUser ? () => _editMessage(i) : null,
          onViewMap: (lat, lon) => _openGisMapScreen(lat, lon, i),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        430;
    return Theme(
      data: ChatStyle.theme(context),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        Expanded(
                          child: Text(
                            widget.isIncognito
                                ? 'Incognito mode'
                                : 'Weather GPT',
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ChatStyle.title.copyWith(
                              fontSize: 21,
                              letterSpacing: -.8,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Open weather map',
                          icon: const Icon(Icons.landscape_rounded),
                          onPressed: () => _openGisMapScreen(),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: ChatStyle.line),
                  Expanded(child: _buildThread()),
                  if (WeatherApiClient.forceOfflineMode)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.offline_bolt_outlined,
                            size: 18,
                            color: ChatStyle.muted,
                          ),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              'Offline mode',
                              style: TextStyle(color: ChatStyle.muted),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              await WeatherApiClient.setForceOfflineMode(false);
                              if (mounted) setState(() {});
                            },
                            child: const Text('Switch online'),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      14,
                      compact ? 0 : 6,
                      14,
                      compact ? 4 : 14,
                    ),
                    child: WeatherComposer(
                      controller: _textController,
                      compact: compact,
                      onSend: _sendMessage,
                      followUp: _messages.isNotEmpty,
                      busy: _isTyping,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
