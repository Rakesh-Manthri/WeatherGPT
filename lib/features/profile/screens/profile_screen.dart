import 'package:flutter/material.dart';
import '../../../core/ui/weather_navigation.dart';
import '../../../core/ui/weather_style.dart';
import '../../chat/screens/chat_screen.dart';
import '../../../core/localization/language_picker_sheet.dart';
import '../../../core/cache/local_chat_store.dart';
import '../../../core/api/supabase_guard.dart';
import 'settings_screen.dart';
import '../../weather/screens/live_weather_screen.dart';

class ProfileScreen extends StatefulWidget {
  final VoidCallback? onBack;

  const ProfileScreen({super.key, this.onBack});

  @override
  State<ProfileScreen> createState() => ProfileScreenState();
}

class ProfileScreenState extends State<ProfileScreen> {
  final _filter = TextEditingController();
  List<({Map<String, dynamic> session, String title})> _chatSessions = [];
  String _query = '';
  bool _loading = true;

  void _setHistory(List<Map<String, dynamic>> sessions) {
    _chatSessions = sessions
        .map((session) => (session: session, title: _title(session)))
        .toList();
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> refreshHistory() => _fetchHistory();

  @override
  void initState() {
    super.initState();
    _fetchHistory();
  }

  Future<void> _fetchHistory() async {
    // 1. Immediately display local Hive cache if available
    final cached = LocalChatStore.getCachedSessions();
    if (mounted &&
        (cached.isNotEmpty || SupabaseGuard.currentUserOrNull == null)) {
      setState(() {
        _setHistory(cached);
        _loading = false;
      });
    }

    // 2. Fetch fresh updates from Supabase in the background (if configured)
    final client = SupabaseGuard.currentUserOrNull == null
        ? null
        : SupabaseGuard.clientOrNull;
    if (client == null) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }

    try {
      final response = await client
          .from('chat_sessions')
          .select(
            'id, title, is_pinned, created_at, chat_messages(content, role, created_at, weather_data)',
          )
          .order('is_pinned', ascending: false)
          .order('created_at', ascending: false)
          .limit(50);

      if (mounted) {
        setState(() {
          _setHistory(response);
          _loading = false;
        });
        // Cache sessions and messages locally in Hive
        LocalChatStore.saveSessionsList(response);
      }
    } catch (e) {
      debugPrint('Error fetching chat sessions from Supabase: $e');
      if (mounted && _chatSessions.isEmpty) {
        final fallbackCached = LocalChatStore.getCachedSessions();
        if (fallbackCached.isNotEmpty) {
          setState(() {
            _setHistory(fallbackCached);
          });
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _togglePin(String sessionId, bool pin) async {
    try {
      await LocalChatStore.updateSessionPin(sessionId, pin);
      if (SupabaseGuard.currentUserOrNull != null) {
        await SupabaseGuard.clientOrNull
            ?.from('chat_sessions')
            .update({'is_pinned': pin})
            .eq('id', sessionId);
      }
      await _fetchHistory();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(pin ? 'Chat pinned to top' : 'Chat unpinned'),
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error toggling pin: $e');
    }
  }

  void _showRenameDialog(
    BuildContext context,
    String sessionId,
    String currentTitle,
  ) {
    final textController = TextEditingController(text: currentTitle);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Rename chat',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1C1C1E),
          ),
        ),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Enter new title...',
            filled: true,
            fillColor: const Color(0xFFF7F7F7),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF757575)),
            ),
          ),
          TextButton(
            onPressed: () async {
              final newTitle = textController.text.trim();
              if (newTitle.isNotEmpty) {
                Navigator.pop(ctx);
                try {
                  await LocalChatStore.updateSessionTitle(sessionId, newTitle);
                  if (SupabaseGuard.currentUserOrNull != null) {
                    await SupabaseGuard.clientOrNull
                        ?.from('chat_sessions')
                        .update({'title': newTitle})
                        .eq('id', sessionId);
                  }
                  await _fetchHistory();
                } catch (e) {
                  debugPrint('Error renaming chat: $e');
                }
              }
            },
            child: const Text(
              'Save',
              style: TextStyle(
                color: Color(0xFF1C1C1E),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context, String sessionId) {
    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Delete chat?',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1C1C1E),
          ),
        ),
        content: const Text(
          'This will permanently delete this conversation and its messages.',
          style: TextStyle(fontSize: 14, color: Color(0xFF555555)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF757575)),
            ),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await LocalChatStore.deleteSession(sessionId);
                if (SupabaseGuard.currentUserOrNull != null) {
                  await SupabaseGuard.clientOrNull
                      ?.from('chat_sessions')
                      .delete()
                      .eq('id', sessionId);
                }
                if (mounted) {
                  setState(() {
                    _chatSessions.removeWhere(
                      (entry) => entry.session['id'] == sessionId,
                    );
                  });
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Chat deleted'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                }
              } catch (e) {
                debugPrint('Error deleting chat: $e');
              }
            },
            child: const Text(
              'Delete',
              style: TextStyle(
                color: Color(0xFFD93025),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showChatOptionsBottomSheet(Map<String, dynamic> session, String title) {
    final pinned = session['is_pinned'] == true;
    final id = session['id'] as String;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: WeatherStyle.paper,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Divider(height: 1, color: WeatherStyle.line),
            ListTile(
              leading: Icon(
                pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
              ),
              title: Text(pinned ? 'Unpin chat' : 'Pin chat to top'),
              onTap: () {
                Navigator.pop(ctx);
                _togglePin(id, !pinned);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename chat'),
              onTap: () {
                Navigator.pop(ctx);
                _showRenameDialog(context, id, title);
              },
            ),
            ListTile(
              textColor: const Color(0xFFB23224),
              iconColor: const Color(0xFFB23224),
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Delete chat'),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDelete(context, id);
              },
            ),
          ],
        ),
      ),
    );
  }

  String _title(Map<String, dynamic> session) {
    final title = session['title']?.toString().trim() ?? '';
    if (title.isNotEmpty && title != 'Weather Conversation') return title;
    for (final message in (session['chat_messages'] as List? ?? [])) {
      final text = message['content']?.toString().trim() ?? '';
      if (message['role'] == 'user' && text.isNotEmpty) return text;
    }
    // Locally saved chat titles used to default to "Weather Conversation".
    for (final message in LocalChatStore.getCachedMessages(session['id'])) {
      if (message.isUser && message.text.trim().isNotEmpty) return message.text;
    }
    return 'Weather conversation';
  }

  Widget _conversation(Map<String, dynamic> session, String title) {
    final pinned = session['is_pinned'] == true;
    final created = DateTime.tryParse(
      session['created_at']?.toString() ?? '',
    )?.toLocal();
    void options() => _showChatOptionsBottomSheet(session, title);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(
        pinned ? Icons.push_pin_rounded : Icons.chat_bubble_outline_rounded,
        color: pinned ? WeatherStyle.teal : WeatherStyle.muted,
        size: 20,
      ),
      minLeadingWidth: 20,
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
      ),
      subtitle: created == null
          ? null
          : Text(
              MaterialLocalizations.of(context).formatMediumDate(created),
              style: const TextStyle(fontSize: 13, color: WeatherStyle.muted),
            ),
      trailing: IconButton(
        tooltip: 'Chat options',
        onPressed: options,
        icon: const Icon(Icons.more_horiz_rounded, color: WeatherStyle.muted),
      ),
      onLongPress: options,
      onTap: () async {
        FocusScope.of(context).unfocus();
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChatScreen(sessionId: session['id']),
          ),
        );
        if (mounted) _fetchHistory();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = SupabaseGuard.currentUserOrNull;
    final username =
        user?.userMetadata?['username']?.toString() ?? user?.email ?? 'Guest';
    final sessions = _chatSessions
        .where((entry) => entry.title.toLowerCase().contains(_query))
        .toList();
    return WeatherSection(
      title: 'Profile',
      onBack: widget.onBack,
      action: TopBarButton(
        icon: Icons.settings_outlined,
        tooltip: 'Settings',
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SettingsScreen()),
          );
          if (mounted) _fetchHistory();
        },
      ),
      child: RefreshIndicator(
        onRefresh: _fetchHistory,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  foregroundColor: WeatherStyle.teal,
                  backgroundColor: WeatherStyle.soft,
                  child: user == null || username.isEmpty
                      ? const Icon(Icons.person_outline_rounded, size: 29)
                      : Text(username.characters.first.toUpperCase()),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WeatherStyle.title.copyWith(
                          fontSize: 26,
                          letterSpacing: -.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        user == null
                            ? 'Chats are saved on this device'
                            : user.email ?? 'Signed in',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: WeatherStyle.muted,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: WeatherStyle.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.wb_sunny_outlined,
                      color: Color(0xFFCE8322),
                    ),
                    title: const Text('Live weather'),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: WeatherStyle.muted,
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const LiveWeatherScreen(),
                      ),
                    ),
                  ),
                  const Divider(
                    height: 1,
                    indent: 56,
                    endIndent: 16,
                    color: WeatherStyle.line,
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.translate_rounded,
                      color: WeatherStyle.teal,
                    ),
                    title: const Text('Language'),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: WeatherStyle.muted,
                    ),
                    onTap: () => LanguagePickerSheet.show(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            Text(
              'Chat history',
              style: WeatherStyle.title.copyWith(
                fontSize: 26,
                letterSpacing: -.9,
              ),
            ),
            const SizedBox(height: 14),
            if (_loading)
              const Center(child: CircularProgressIndicator.adaptive())
            else if (_chatSessions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    WeatherMark(size: 42),
                    SizedBox(height: 16),
                    Text(
                      'Your saved conversations will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: WeatherStyle.muted),
                    ),
                  ],
                ),
              )
            else ...[
              TextField(
                controller: _filter,
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Search conversations',
                  hintStyle: const TextStyle(color: WeatherStyle.muted),
                  filled: true,
                  fillColor: const Color(0xFFEFEFEB),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: WeatherStyle.muted,
                  ),
                  suffixIcon: _filter.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _filter.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
              if (sessions.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 32),
                  child: Text(
                    'No matching conversations',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final pinned in [true, false])
                if (sessions.any(
                  (entry) => (entry.session['is_pinned'] == true) == pinned,
                )) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 22, 0, 4),
                    child: Text(
                      pinned ? 'Pinned' : 'Recent',
                      style: const TextStyle(
                        color: WeatherStyle.teal,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  for (final (:session, :title) in sessions)
                    if ((session['is_pinned'] == true) == pinned)
                      _conversation(session, title),
                ],
            ],
          ],
        ),
      ),
    );
  }
}
