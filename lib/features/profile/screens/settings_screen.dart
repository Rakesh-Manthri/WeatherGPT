import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/screens/auth_screen.dart';
import '../../../core/localization/language_picker_sheet.dart';
import '../../../core/api/weather_api_client.dart';
import '../../../core/ai/device_capability_checker.dart';
import '../../../core/ai/offline_edge_ai_service.dart';
import '../../../core/cache/offline_weather_cache.dart';
import '../../../core/api/supabase_guard.dart';
import '../../../core/ui/weather_navigation.dart';
import '../../../core/ui/weather_style.dart';
import '../../../core/ui/adaptive_weather_logo.dart';
import '../../../core/ui/dynamic_app_icon_service.dart';
import '../widgets/app_icon_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _usernameController = TextEditingController();
  bool _isEditing = false;
  bool _isSaving = false;
  bool _offlineMode = WeatherApiClient.forceOfflineMode;
  String _selectedProvider = WeatherApiClient.primaryProvider;
  bool _isSyncingCache = false;
  String _cacheSummary = 'Loading cache...';
  DeviceCapabilityResult? _capabilityResult;

  @override
  void initState() {
    super.initState();
    final user = SupabaseGuard.currentUserOrNull;
    _usernameController.text =
        user?.userMetadata?['username'] ?? user?.email?.split('@').first ?? '';
    _loadOfflineEdgeState();
  }

  Future<void> _loadOfflineEdgeState() async {
    await WeatherApiClient.loadOfflinePreference();
    await WeatherApiClient.loadProviderPreference();
    await OfflineEdgeAiService.instance.init();
    final cap = await DeviceCapabilityChecker.check();
    final cacheAge = await OfflineWeatherCache.instance.getCacheAgeString(provider: _selectedProvider);
    final data = await OfflineWeatherCache.instance.getCachedTelemetry(provider: _selectedProvider);
    await DynamicAppIconService.instance.init(cachedTelemetry: data);
    if (mounted) {
      setState(() {
        _capabilityResult = cap;
        _offlineMode = WeatherApiClient.forceOfflineMode;
        _selectedProvider = WeatherApiClient.primaryProvider;
        if (data != null) {
          final loc = data['location_name'] ?? 'Local Area';
          final temp = data['temperature'] ?? '--';
          final cond = data['condition'] ?? '';
          _cacheSummary = '$loc • $temp°C ${cond.isNotEmpty ? '($cond) ' : ''}• Cached $cacheAge';
        } else {
          _cacheSummary = 'No offline telemetry cached yet';
        }
      });
    }
  }

  void _showProviderSelectionSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Primary Weather Provider',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1C1C1E),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Choose which meteorological engine generates forecasts and caches local telemetry.',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 20),
                    // Option 1: WeatherNext 3
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        Navigator.pop(ctx);
                        await WeatherApiClient.setPrimaryProvider('weathernext');
                        if (!mounted) return;
                        setState(() => _selectedProvider = 'weathernext');
                        _loadOfflineEdgeState();
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Primary provider set to WeatherNext 3 (Google DeepMind)'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _selectedProvider == 'weathernext'
                              ? const Color(0xFFE8F0FE)
                              : const Color(0xFFF8F9FA),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _selectedProvider == 'weathernext'
                                ? const Color(0xFF1A73E8)
                                : const Color(0xFFE0E0E0),
                            width: _selectedProvider == 'weathernext' ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: _selectedProvider == 'weathernext'
                                    ? const Color(0xFF1A73E8)
                                    : Colors.grey.shade200,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.auto_awesome,
                                size: 20,
                                color: _selectedProvider == 'weathernext'
                                    ? Colors.white
                                    : Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Flexible(
                                        child: Text(
                                          'WeatherNext 3 (DeepMind)',
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF1C1C1E),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF1A73E8),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'Recommended',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '64-member physical ensemble • 0.1° (~10km) global NWP • Probabilistic spread & fallback',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.grey.shade600,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_selectedProvider == 'weathernext')
                              const Icon(Icons.check_circle_rounded, color: Color(0xFF1A73E8), size: 22),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Option 2: Open-Meteo
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        Navigator.pop(ctx);
                        await WeatherApiClient.setPrimaryProvider('openmeteo');
                        if (!mounted) return;
                        setState(() => _selectedProvider = 'openmeteo');
                        _loadOfflineEdgeState();
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Primary provider set to Open-Meteo (Global NWP)'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _selectedProvider == 'openmeteo'
                              ? const Color(0xFFE8F5E9)
                              : const Color(0xFFF8F9FA),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _selectedProvider == 'openmeteo'
                                ? const Color(0xFF2E7D32)
                                : const Color(0xFFE0E0E0),
                            width: _selectedProvider == 'openmeteo' ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: _selectedProvider == 'openmeteo'
                                    ? const Color(0xFF2E7D32)
                                    : Colors.grey.shade200,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.public,
                                size: 20,
                                color: _selectedProvider == 'openmeteo'
                                    ? Colors.white
                                    : Colors.grey.shade700,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Open-Meteo (Global NWP)',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF1C1C1E),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Global multi-model NWP (ECMWF, GFS, DWD) • Deterministic ground telemetry',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.grey.shade600,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_selectedProvider == 'openmeteo')
                              const Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D32), size: 22),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _handleDeleteModel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Delete On-Device Model?',
          style: TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF1C1C1E)),
        ),
        content: const Text(
          'This will delete the 352MB Qwen2.5 GGUF model weights from device storage. You can re-download it anytime.',
          style: TextStyle(color: Color(0xFF555555)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF555555))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete (Free 352MB)', style: TextStyle(color: Color(0xFFD93025))),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await OfflineEdgeAiService.instance.deleteModel();
      await _loadOfflineEdgeState();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Model deleted. 352MB storage reclaimed.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _syncLiveCache() async {
    setState(() => _isSyncingCache = true);
    try {
      final res = await OfflineWeatherCache.instance.syncFromLiveOpenMeteo();
      await _loadOfflineEdgeState();
      if (mounted) {
        final loc = res?['location_name'] ?? 'Local Area';
        final temp = res?['temperature'] ?? '--';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Live cache refreshed: $loc ($temp°C)'),
            duration: const Duration(seconds: 2),
            backgroundColor: const Color(0xFF2E7D32),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to sync live weather: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingCache = false);
    }
  }

  Future<void> _clearCache() async {
    await OfflineWeatherCache.instance.clear();
    await _loadOfflineEdgeState();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Offline telemetry cache cleared'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    super.dispose();
  }

  Future<void> _saveUsername() async {
    final newUsername = _usernameController.text.trim();
    if (newUsername.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(data: {'username': newUsername}),
      );
      if (mounted) {
        setState(() {
          _isEditing = false;
          _isSaving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile updated'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Sign Out',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: Color(0xFF1C1C1E),
          ),
        ),
        content: const Text(
          'Are you sure you want to sign out?',
          style: TextStyle(color: Color(0xFF555555)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF555555)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Sign Out',
              style: TextStyle(
                color: Color(0xFFD93025),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await Supabase.instance.client.auth.signOut();
      if (mounted) {
        // Pop all the way back to root
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = SupabaseGuard.currentUserOrNull;
    final username = user?.userMetadata?['username'] ?? user?.email?.split('@').first ?? 'User';
    final email = user?.email ?? 'Not signed in';
    final isSignedIn = user != null;
    final capable = _capabilityResult?.isCapable;

    return WeatherSection(
      title: 'Settings',
      action: TopBarButton(
        icon: Icons.translate_rounded,
        tooltip: 'Choose language',
        onPressed: () => LanguagePickerSheet.show(context),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
        children: [
          if (isSignedIn) ...[
            // Profile Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  // Avatar
                  CircleAvatar(
                    radius: 40,
                    backgroundColor: const Color(0xFFEFEFEF),
                    child: Text(
                      username.isNotEmpty ? username[0].toUpperCase() : 'U',
                      style: const TextStyle(
                        fontSize: 32,
                        color: Color(0xFF555555),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Username (editable)
                  if (_isEditing)
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _usernameController,
                            autofocus: true,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1C1C1E),
                            ),
                            decoration: InputDecoration(
                              hintText: 'Username',
                              hintStyle: TextStyle(color: Colors.grey.shade400),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: Color(0xFFE0E0E0)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: Color(0xFFE0E0E0)),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: Color(0xFF1C1C1E), width: 1.5),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _isSaving
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF1C1C1E),
                                ),
                              )
                            : IconButton(
                                icon: const Icon(Icons.check_rounded, color: Color(0xFF1C1C1E)),
                                onPressed: _saveUsername,
                              ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: WeatherStyle.muted),
                          onPressed: () {
                            setState(() {
                              _isEditing = false;
                              _usernameController.text = username;
                            });
                          },
                        ),
                      ],
                    )
                  else
                    Text(
                      username,
                      style: const TextStyle(
                        fontFamily: 'Source Serif',
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1C1C1E),
                      ),
                    ),

                  const SizedBox(height: 6),

                  // Email
                  Text(
                    email,
                    style: const TextStyle(
                      fontSize: 14,
                      color: WeatherStyle.muted,
                      letterSpacing: -0.1,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Edit Profile Option
            _SettingsTile(
              icon: Icons.edit_outlined,
              title: 'Edit Profile',
              subtitle: 'Change your display name',
              onTap: () => setState(() => _isEditing = true),
            ),
          ] else
            _SettingsTile(
              icon: Icons.login_rounded,
              title: 'Sign in',
              subtitle: 'Sync chats across your devices',
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AuthScreen()),
                );
                if (mounted) setState(() {});
              },
            ),

          const SizedBox(height: 24),

          // Weather Providers & Intelligence Section Header
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              'Weather provider',
              style: TextStyle(
                fontFamily: 'Source Serif',
                fontSize: 22,
                fontWeight: FontWeight.w500,
                letterSpacing: -.6,
                color: WeatherStyle.ink,
              ),
            ),
          ),

          // Weather Provider Priority Selection Tile
          _SettingsTile(
            icon: _selectedProvider == 'weathernext' ? Icons.auto_awesome : Icons.public,
            iconColor: _selectedProvider == 'weathernext'
                ? const Color(0xFF1A73E8)
                : const Color(0xFF2E7D32),
            iconBgColor: _selectedProvider == 'weathernext'
                ? const Color(0xFFE8F0FE)
                : const Color(0xFFE8F5E9),
            title: _selectedProvider == 'weathernext'
                ? 'WeatherNext 3 (Google DeepMind)'
                : 'Open-Meteo (Global NWP)',
            subtitle: _selectedProvider == 'weathernext'
                ? '64 forecast scenarios at 0.1° resolution'
                : 'Combines forecasts from multiple global models',
            onTap: _showProviderSelectionSheet,
          ),

          const SizedBox(height: 24),

          // App Icon & Dynamic Logo Section
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              'App icon & logo',
              style: TextStyle(
                fontFamily: 'Source Serif',
                fontSize: 22,
                fontWeight: FontWeight.w500,
                letterSpacing: -.6,
                color: WeatherStyle.ink,
              ),
            ),
          ),

          ValueListenableBuilder<WeatherLogoState>(
            valueListenable: DynamicAppIconService.instance.currentLogoState,
            builder: (context, logoState, _) {
              return ValueListenableBuilder<String>(
                valueListenable: DynamicAppIconService.instance.selectedIconKey,
                builder: (context, selectedKey, _) {
                  final selectedLabel =
                      WeatherLogoState.fromId(selectedKey)?.label ??
                      'Classic default';
                  return _SettingsTile(
                    icon: Icons.palette_outlined,
                    leadingWidget: AdaptiveWeatherLogo(
                      state: logoState,
                      size: 40,
                    ),
                    title: 'Choose app icon & logo',
                    subtitle: DynamicAppIconService.instance.isIosManualOnly
                        ? 'Icon: $selectedLabel · Manual switch (iOS alerts on change)'
                        : 'Logo: ${logoState.label} · Icon: $selectedLabel',
                    onTap: () => AppIconPickerSheet.show(context),
                  );
                },
              );
            },
          ),

          if (DynamicAppIconService.instance.supportsAutomaticBackgroundSwitch) ...[
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: WeatherStyle.soft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.auto_awesome_outlined,
                      size: 20,
                      color: WeatherStyle.teal,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Weather-reactive app icon',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1C1C1E),
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Updates your launcher icon when moving to background (max once every 2 hours)',
                          style: TextStyle(
                            fontSize: 13,
                            color: WeatherStyle.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable:
                        DynamicAppIconService.instance.autoReactiveEnabled,
                    builder: (context, enabled, _) => Switch.adaptive(
                      value: enabled,
                      activeTrackColor: WeatherStyle.teal,
                      onChanged: (val) async {
                        await DynamicAppIconService.instance
                            .setAutoReactiveEnabled(val);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 24),

          // Offline Edge AI Section Header
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              'Offline weather and AI',
              style: TextStyle(
                fontFamily: 'Source Serif',
                fontSize: 22,
                fontWeight: FontWeight.w500,
                letterSpacing: -.6,
                color: WeatherStyle.ink,
              ),
            ),
          ),

          // Offline Mode Force Switch
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _offlineMode ? const Color(0xFFFFF3E0) : const Color(0xFFF5F5F5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.offline_bolt_rounded,
                    size: 20,
                    color: _offlineMode ? const Color(0xFFF57C00) : const Color(0xFF555555),
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Offline mode',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1C1C1E),
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Answer questions on this device using Qwen2.5',
                        style: TextStyle(fontSize: 13, color: WeatherStyle.muted),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: _offlineMode,
                  activeTrackColor: const Color(0xFFF57C00),
                  onChanged: (val) async {
                    await WeatherApiClient.setForceOfflineMode(val);
                    setState(() => _offlineMode = val);
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Device Hardware Capability Check Tile
          _SettingsTile(
            icon: capable == null
                ? Icons.phone_android_rounded
                : capable
                ? Icons.verified_user_rounded
                : Icons.warning_amber_rounded,
            iconColor: capable == false ? const Color(0xFFE65100) : WeatherStyle.teal,
            iconBgColor: capable == false ? const Color(0xFFFFF3E0) : WeatherStyle.soft,
            title: 'Device compatibility',
            subtitle: _capabilityResult != null
                ? '${_capabilityResult!.freeStorageMb} MB free · ${_capabilityResult!.totalRamMb} MB RAM'
                : 'Checking this device…',
            trailing: capable == null
                ? null
                : Icon(
                    capable ? Icons.check_circle_outline : Icons.info_outline_rounded,
                    color: capable ? WeatherStyle.teal : const Color(0xFFE65100),
                    semanticLabel: capable ? 'Compatible' : 'Incompatible',
                  ),
            onTap: () async {
              final cap = await DeviceCapabilityChecker.check(forceRefresh: true);
              if (!mounted) return;
              setState(() => _capabilityResult = cap);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(cap.reason),
                    backgroundColor: cap.isCapable
                        ? const Color(0xFF2E7D32)
                        : const Color(0xFFD32F2F),
                  ),
                );
              }
            },
          ),

          const SizedBox(height: 10),

          // Model Management Tile
          ValueListenableBuilder<EdgeAiStatus>(
            valueListenable: OfflineEdgeAiService.instance.statusNotifier,
            builder: (context, status, _) {
              final isReady = status == EdgeAiStatus.ready;
              final isDownloading = status == EdgeAiStatus.downloading;
              final isLoading = status == EdgeAiStatus.loading;
              final isCapable = _capabilityResult?.isCapable ?? true;

              if (isDownloading) {
                return ValueListenableBuilder<double>(
                  valueListenable: OfflineEdgeAiService.instance.downloadProgressNotifier,
                  builder: (context, progress, _) {
                    final pct = (progress * 100).toInt();
                    final mb = (progress * 352).toInt();
                    return _SettingsTile(
                      icon: Icons.downloading_rounded,
                      iconColor: const Color(0xFFF57C00),
                      iconBgColor: const Color(0xFFFFF3E0),
                      title: 'Downloading Qwen2.5-0.5B Model',
                      subtitle: '$pct% ($mb MB / 352 MB)',
                      extraContent: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress > 0 ? progress : null,
                            backgroundColor: const Color(0xFFF0F0F0),
                            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFF57C00)),
                            minHeight: 6,
                          ),
                        ),
                      ),
                      trailing: TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          OfflineEdgeAiService.instance.cancelDownload();
                        },
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                            color: Color(0xFFD93025),
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    );
                  },
                );
              }

              if (isReady) {
                return _SettingsTile(
                  icon: Icons.check_circle_rounded,
                  iconColor: const Color(0xFF2E7D32),
                  iconBgColor: const Color(0xFFE8F5E9),
                  title: 'Qwen2.5-0.5B-Instruct Model',
                  subtitle: 'Quantized INT4 (~352MB) • Ready for offline inference',
                  trailing: IconButton(
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFD93025),
                      size: 22,
                    ),
                    tooltip: 'Delete Model to reclaim 352MB',
                    onPressed: _handleDeleteModel,
                  ),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Qwen2.5-0.5B INT4 is verified and ready on this device.'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                );
              }

              if (isLoading) {
                return const _SettingsTile(
                  icon: Icons.bolt_rounded,
                  iconColor: Color(0xFFF57C00),
                  iconBgColor: Color(0xFFFFF3E0),
                  title: 'Qwen2.5-0.5B-Instruct Model',
                  subtitle: 'Loading weights into RAM...',
                  trailing: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF57C00)),
                    ),
                  ),
                );
              }

              // Not downloaded state
              if (!isCapable) {
                return _SettingsTile(
                  icon: Icons.memory_rounded,
                  iconColor: const Color(0xFF9E9E9E),
                  iconBgColor: const Color(0xFFEEEEEE),
                  title: 'Qwen2.5-0.5B-Instruct Model',
                  subtitle:
                      'Download Disabled: ${_capabilityResult?.reason ?? 'Device not capable'}',
                  trailing: const Icon(Icons.block_rounded, size: 20, color: Color(0xFFD32F2F)),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          _capabilityResult?.reason ?? 'This device does not meet the hardware requirements to run the offline SLM.',
                        ),
                        backgroundColor: const Color(0xFFD32F2F),
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  },
                );
              }

              return _SettingsTile(
                icon: Icons.download_rounded,
                iconColor: const Color(0xFF1A73E8),
                iconBgColor: const Color(0xFFE8F1FC),
                title: 'Download Qwen2.5-0.5B Model',
                subtitle: '352 MB download · Needs 500 MB of free space',
                trailing: const Icon(Icons.download_rounded, size: 20, color: Color(0xFF1A73E8)),
                onTap: () async {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Starting download of Qwen2.5-0.5B weights (~352 MB)...'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                  await OfflineEdgeAiService.instance.downloadModel();
                  if (mounted) setState(() {});
                },
              );
            },
          ),

          const SizedBox(height: 10),

          // Cache Telemetry Status
          _SettingsTile(
            icon: Icons.cached_rounded,
            title: 'Saved weather data',
            subtitle: _cacheSummary,
            onTap: () async {
              await _loadOfflineEdgeState();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Cache status: $_cacheSummary'),
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            },
          ),

          const SizedBox(height: 10),

          // Sync Live Weather into Cache
          _SettingsTile(
            icon: Icons.sync_rounded,
            title: 'Update saved weather',
            subtitle: _isSyncingCache
                ? 'Fetching live satellite & ground telemetry...'
                : 'Get the latest readings from Open-Meteo',
            onTap: _isSyncingCache ? null : _syncLiveCache,
          ),

          const SizedBox(height: 10),

          // Clear Offline Cache
          _SettingsTile(
            icon: Icons.delete_sweep_outlined,
            title: 'Clear weather data',
            subtitle: 'Remove saved weather readings from this device',
            onTap: _clearCache,
          ),

          const SizedBox(height: 20),
          // Logout
          if (isSignedIn)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: _signOut,
                  icon: const Icon(Icons.logout_rounded, size: 20, color: Color(0xFFD93025)),
                  label: const Text(
                    'Log Out',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFD93025),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFE0E0E0)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Reusable settings list tile
class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final Widget? leadingWidget;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? extraContent;
  final Color? iconColor;
  final Color? iconBgColor;

  const _SettingsTile({
    required this.icon,
    this.leadingWidget,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.trailing,
    this.extraContent,
    this.iconColor,
    this.iconBgColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    leadingWidget ??
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: iconBgColor ?? WeatherStyle.soft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            icon,
                            size: 20,
                            color: iconColor ?? WeatherStyle.teal,
                          ),
                        ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1C1C1E),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: const TextStyle(
                              fontSize: 13,
                              color: WeatherStyle.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (trailing != null)
                      trailing!
                    else if (onTap != null)
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: Color(0xFFCCCCCC),
                      ),
                  ],
                ),
                ?extraContent,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
