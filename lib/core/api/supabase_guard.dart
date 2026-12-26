import 'package:supabase_flutter/supabase_flutter.dart';

/// Safe access helpers for Supabase when running without `.env` credentials
/// (e.g. offline mode, fresh clones, or local widget tests).
class SupabaseGuard {
  SupabaseGuard._();

  static bool isConfiguredUrl(String? url) {
    if (url == null) return false;
    final trimmed = url.trim();
    return (trimmed.startsWith('https://') || trimmed.startsWith('http://')) &&
        !trimmed.contains('your_supabase_url') &&
        !trimmed.contains('your-project.supabase.co');
  }

  static bool isConfiguredKey(String? key) {
    if (key == null) return false;
    final trimmed = key.trim();
    return trimmed.isNotEmpty && !trimmed.startsWith('your_supabase_');
  }

  static SupabaseClient? get clientOrNull {
    try {
      return Supabase.instance.isInitialized ? Supabase.instance.client : null;
    } catch (_) {
      return null;
    }
  }

  static User? get currentUserOrNull {
    try {
      return clientOrNull?.auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  static Session? get currentSessionOrNull {
    try {
      return clientOrNull?.auth.currentSession;
    } catch (_) {
      return null;
    }
  }
}
