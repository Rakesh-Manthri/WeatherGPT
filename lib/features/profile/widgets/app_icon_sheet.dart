import 'package:flutter/material.dart';
import '../../../core/ui/adaptive_weather_logo.dart';
import '../../../core/ui/dynamic_app_icon_service.dart';
import '../../../core/ui/weather_style.dart';

/// Interactive bottom sheet to preview all 12 adaptive weather logos (with
/// Play/Pause ambient animation) and choose a manual launcher icon.
class AppIconPickerSheet extends StatefulWidget {
  const AppIconPickerSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: WeatherStyle.paper,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const AppIconPickerSheet(),
    );
  }

  @override
  State<AppIconPickerSheet> createState() => _AppIconPickerSheetState();
}

class _AppIconPickerSheetState extends State<AppIconPickerSheet> {
  bool _animatePreview = false;
  late WeatherLogoState _previewState;
  bool _isApplying = false;

  @override
  void initState() {
    super.initState();
    final selectedKey = DynamicAppIconService.instance.selectedIconKey.value;
    _previewState =
        WeatherLogoState.fromId(selectedKey) ??
        DynamicAppIconService.instance.currentLogoState.value;
  }

  Future<void> _selectIcon(String iconKey, String label) async {
    if (_isApplying) return;
    setState(() => _isApplying = true);
    final messenger = ScaffoldMessenger.of(context);
    final service = DynamicAppIconService.instance;
    final state = WeatherLogoState.fromId(iconKey);
    if (state != null) {
      setState(() => _previewState = state);
    }

    await service.applyManualIcon(iconKey);
    if (!mounted) return;
    setState(() => _isApplying = false);
    final isAndroid = service.supportsAutomaticBackgroundSwitch;
    final isIos = service.isIosManualOnly;
    final note = isIos
        ? 'Requested $label icon. Confirm the iOS system alert to finish.'
        : isAndroid
        ? 'App icon set to $label. Your launcher may take a few seconds to refresh.'
        : 'In-app logo preview set to $label.';
    messenger.showSnackBar(
      SnackBar(content: Text(note), duration: const Duration(seconds: 3)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = DynamicAppIconService.instance;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          children: [
            const Text(
              'App icon & logo',
              style: TextStyle(
                fontFamily: 'Source Serif',
                fontSize: 24,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.6,
                color: WeatherStyle.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              service.isIosManualOnly
                  ? 'Pick a launcher icon below. iOS shows a confirmation alert on every change and does not allow silent automatic swaps.'
                  : 'The in-app logo adapts live to your forecast. Pick a static launcher icon below, or enable weather-reactive switching on Android.',
              style: const TextStyle(fontSize: 13, color: WeatherStyle.muted),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: WeatherStyle.line),
              ),
              child: Row(
                children: [
                  AdaptiveWeatherLogo(
                    state: _previewState,
                    size: 76,
                    continuousAnimation: _animatePreview,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _previewState.label,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: WeatherStyle.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Live in-app preview',
                          style: TextStyle(
                            fontSize: 13,
                            color: WeatherStyle.muted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () => setState(
                            () => _animatePreview = !_animatePreview,
                          ),
                          icon: Icon(
                            _animatePreview
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _animatePreview
                                ? 'Pause motion'
                                : 'Play motion',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: WeatherStyle.teal,
                            side: const BorderSide(color: WeatherStyle.line),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder<String>(
              valueListenable: service.selectedIconKey,
              builder: (context, selectedKey, _) {
                final isDefaultSelected =
                    selectedKey == DynamicAppIconService.defaultIconKey;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: isDefaultSelected
                              ? WeatherStyle.teal
                              : WeatherStyle.line,
                          width: isDefaultSelected ? 1.5 : 1,
                        ),
                      ),
                      tileColor: Colors.white,
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/logo.png',
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.wb_sunny_rounded,
                            color: WeatherStyle.teal,
                          ),
                        ),
                      ),
                      title: const Text(
                        'Classic default icon',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Original Weather GPT launcher icon',
                        style: TextStyle(
                          fontSize: 12,
                          color: WeatherStyle.muted,
                        ),
                      ),
                      trailing: isDefaultSelected
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: WeatherStyle.teal,
                            )
                          : null,
                      onTap: _isApplying
                          ? null
                          : () => _selectIcon(
                              DynamicAppIconService.defaultIconKey,
                              'Classic default',
                            ),
                    ),
                    const SizedBox(height: 14),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: WeatherLogoState.values.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            childAspectRatio: 0.88,
                          ),
                      itemBuilder: (context, index) {
                        final state = WeatherLogoState.values[index];
                        final isSelected = selectedKey == state.id;
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: _isApplying
                              ? null
                              : () => _selectIcon(state.id, state.label),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? WeatherStyle.soft
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? WeatherStyle.teal
                                    : WeatherStyle.line,
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AdaptiveWeatherLogo(state: state, size: 46),
                                const SizedBox(height: 8),
                                Text(
                                  state.label,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: WeatherStyle.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}
