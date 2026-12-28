import 'package:flutter/material.dart';

/// Compact floating panel for toggling ISRO/NRSC Bhuvan Phase A WMS overlays,
/// adjusting layer opacity, viewing LULC/Slope legends, and inspecting point
/// built-up + low-slope flood vulnerability.
class BhuvanOverlayPanel extends StatelessWidget {
  final bool showLulc;
  final bool showSlope;
  final bool showBoundaries;
  final bool showWaterBodies;
  final double opacity;
  final bool isLoadingVulnerability;
  final bool isBackendOffline;
  final int lakeCount;
  final Map<String, dynamic>? vulnerability;
  final VoidCallback onToggleLulc;
  final VoidCallback onToggleSlope;
  final VoidCallback onToggleBoundaries;
  final VoidCallback onToggleWaterBodies;
  final ValueChanged<double> onOpacityChanged;
  final VoidCallback onInspectCenter;
  final VoidCallback onOpenLakesSheet;

  const BhuvanOverlayPanel({
    super.key,
    required this.showLulc,
    required this.showSlope,
    required this.showBoundaries,
    this.showWaterBodies = false,
    required this.opacity,
    required this.isLoadingVulnerability,
    required this.isBackendOffline,
    this.lakeCount = 0,
    required this.vulnerability,
    required this.onToggleLulc,
    required this.onToggleSlope,
    required this.onToggleBoundaries,
    required this.onToggleWaterBodies,
    required this.onOpacityChanged,
    required this.onInspectCenter,
    required this.onOpenLakesSheet,
  });

  Color _levelColor(String level) {
    switch (level.toUpperCase()) {
      case 'HIGH':
        return const Color(0xFFFF5252);
      case 'MODERATE':
        return const Color(0xFFFFD600);
      case 'LOW':
        return const Color(0xFF00E676);
      default:
        return Colors.white54;
    }
  }

  @override
  Widget build(BuildContext context) {
    final vuln = vulnerability;
    final level = (vuln?['level']?.toString() ?? 'UNKNOWN').toUpperCase();
    final score = vuln?['score'] as num?;
    final lulc = vuln?['lulc'] as Map?;
    final slope = vuln?['slope'] as Map?;
    final boundary = vuln?['boundary'] as Map?;
    final sources = (vuln?['sources'] as List?)?.map((e) => e.toString()).toList() ?? const [];

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Icon(Icons.layers_rounded, size: 16, color: Color(0xFF00E676)),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Bhuvan GIS Layers (Phase A)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              GestureDetector(
                onTap: onOpenLakesSheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.water_rounded, size: 12, color: Color(0xFF38BDF8)),
                      const SizedBox(width: 4),
                      Text(
                        lakeCount > 0 ? 'Lakes ($lakeCount)' : 'Lakes & Rain',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: onInspectCenter,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.my_location_rounded, size: 12, color: Colors.white70),
                      SizedBox(width: 4),
                      Text(
                        'Inspect',
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Layer Toggle Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _LayerChip(
                  label: 'Hyderabad LULC',
                  selected: showLulc,
                  accent: const Color(0xFFFF5252),
                  onTap: onToggleLulc,
                ),
                const SizedBox(width: 6),
                _LayerChip(
                  label: 'TS Slope (%)',
                  selected: showSlope,
                  accent: const Color(0xFF8BC34A),
                  onTap: onToggleSlope,
                ),
                const SizedBox(width: 6),
                _LayerChip(
                  label: 'Mandal Borders',
                  selected: showBoundaries,
                  accent: const Color(0xFF38BDF8),
                  onTap: onToggleBoundaries,
                ),
                const SizedBox(width: 6),
                _LayerChip(
                  label: 'Water Bodies',
                  selected: showWaterBodies,
                  accent: const Color(0xFF0EA5E9),
                  onTap: onToggleWaterBodies,
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // Opacity Slider
          Row(
            children: [
              const Text(
                'Opacity',
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: const Color(0xFF00E676),
                    inactiveTrackColor: Colors.white24,
                    thumbColor: const Color(0xFF00E676),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                  ),
                  child: Slider(
                    value: opacity.clamp(0.2, 0.85),
                    min: 0.2,
                    max: 0.85,
                    onChanged: onOpacityChanged,
                  ),
                ),
              ),
              Text(
                '${(opacity * 100).round()}%',
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),

          // Compact active legend
          if (showLulc) ...[
            const Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                _LegendDot(color: Color(0xFFFF0000), label: 'Urban'),
                _LegendDot(color: Color(0xFFFF7F7F), label: 'Peri-Urban'),
                _LegendDot(color: Color(0xFFFFFF73), label: 'Agri'),
                _LegendDot(color: Color(0xFF50BB3E), label: 'Forest'),
                _LegendDot(color: Color(0xFF009999), label: 'Wetland'),
                _LegendDot(color: Color(0xFF3399FF), label: 'Water'),
              ],
            ),
            const SizedBox(height: 6),
          ],
          if (showSlope) ...[
            const Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                _LegendDot(color: Color(0xFF38A800), label: '0–1%'),
                _LegendDot(color: Color(0xFF6FC400), label: '1–3%'),
                _LegendDot(color: Color(0xFFB0E000), label: '3–8%'),
                _LegendDot(color: Color(0xFFFFFF00), label: '8–15%'),
                _LegendDot(color: Color(0xFFFFAA00), label: '15–30%'),
                _LegendDot(color: Color(0xFFFF5500), label: '>30%'),
              ],
            ),
            const SizedBox(height: 6),
          ],

          // Vulnerability Inspection Summary
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _levelColor(level).withValues(alpha: 0.35)),
            ),
            child: isLoadingVulnerability
                ? const Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF00E676)),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Querying Bhuvan LULC & slope...',
                        style: TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: _levelColor(level).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Flood Risk: $level${score != null ? ' (${(score * 100).round()}%)' : ''}',
                              style: TextStyle(
                                color: _levelColor(level),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const Spacer(),
                          const Text(
                            'Tap map to inspect',
                            style: TextStyle(color: Colors.white38, fontSize: 10),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (boundary != null && (boundary['mandal'] != null || boundary['district'] != null))
                        Text(
                          '${boundary['mandal'] ?? ''}${(boundary['mandal'] != null && boundary['district'] != null) ? ' • ' : ''}${boundary['district'] ?? ''}',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      if (lulc != null && lulc['lc_code'] != null)
                        Text(
                          'LULC: ${lulc['class_l3'] ?? lulc['class_l2'] ?? lulc['class_l1']} (${lulc['lc_code']})${lulc['feature_name'] != null ? ' — ${lulc['feature_name']}' : ''}',
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      if (slope != null && slope['range'] != null)
                        Text(
                          'Slope: ${slope['range']}',
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      if (vuln?['summary'] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            vuln!['summary'].toString(),
                            style: const TextStyle(color: Colors.white60, fontSize: 10.5),
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        isBackendOffline
                            ? 'Source: ISRO/NRSC Bhuvan (offline preview — start backend for live tiles)'
                            : 'Source: ISRO/NRSC Bhuvan${sources.isNotEmpty ? ' • ${sources.join(', ')}' : ''}',
                        style: const TextStyle(color: Colors.white38, fontSize: 9.5),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _LayerChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _LayerChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
              size: 13,
              color: selected ? accent : Colors.white54,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white70,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10)),
      ],
    );
  }
}
