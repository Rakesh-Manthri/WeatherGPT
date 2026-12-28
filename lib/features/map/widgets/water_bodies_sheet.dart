import 'package:flutter/material.dart';

/// Bottom sheet displaying tracked Bhuvan SISDP v2 water bodies (M2) with
/// honest GEE time-series status, optional extent sparkbars when GEE metrics exist,
/// and calibrated ERA5/IMD extreme-rainfall baseline (M3).
class WaterBodiesAndBaselineSheet extends StatelessWidget {
  final List<Map<String, dynamic>> lakes;
  final Map<String, dynamic>? historicalBaseline;
  final ValueChanged<Map<String, dynamic>>? onSelectLake;

  const WaterBodiesAndBaselineSheet({
    super.key,
    required this.lakes,
    this.historicalBaseline,
    this.onSelectLake,
  });

  Color _flagColor(String flag) {
    switch (flag.toUpperCase()) {
      case 'SHRINKING':
        return const Color(0xFFFF5252);
      case 'HIGHLY_SEASONAL':
        return const Color(0xFFFFD600);
      case 'STABLE':
      case 'EXPANDING':
        return const Color(0xFF00E676);
      default:
        return const Color(0xFF38BDF8);
    }
  }

  String _flagLabel(String flag) {
    switch (flag.toUpperCase()) {
      case 'PENDING_GEE':
        return 'Bhuvan Polygon • GEE Pending';
      case 'SHRINKING':
        return 'Shrinking';
      case 'HIGHLY_SEASONAL':
        return 'Highly Seasonal';
      case 'STABLE':
        return 'Stable';
      case 'EXPANDING':
        return 'Expanding';
      default:
        return flag;
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseline = historicalBaseline;
    final hasBaseline = baseline != null && baseline['status'] == 'calibrated';
    final th = (baseline?['calibrated_thresholds'] as Map?) ?? const {};
    final rl1 = ((baseline?['return_periods'] as Map?)?['1d'] as Map?)?['return_levels_mm'] as Map? ?? const {};

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.72),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Row(
            children: [
              Icon(Icons.water_rounded, color: Color(0xFF38BDF8), size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Lakes & Rainfall Thresholds',
                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (hasBaseline) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF00E676).withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Historical Baseline • ${baseline['matched_district']} (${baseline['years_covered']})',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '1-Day Return Periods (ERA5 Gumbel): 2yr ${rl1['2yr']}mm • 5yr ${rl1['5yr']}mm • 25yr ${rl1['25yr']}mm • 100yr ${rl1['100yr']}mm',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Alert Thresholds (24h, IMD-capped): ADV ≥ ${th['advisory_24h_mm']}mm • WARN ≥ ${th['warning_24h_mm']}mm • CRIT ≥ ${th['critical_24h_mm']}mm',
                    style: const TextStyle(color: Color(0xFF00E676), fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Caveat: ERA5 0.25° smooths localized urban convective peaks vs IMD gauges.',
                    style: TextStyle(color: Colors.white38, fontSize: 9.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          Text(
            'Tracked Water Bodies (${lakes.length})',
            style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),

          Flexible(
            child: lakes.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'Connect to the WeatherGPT backend to load verified Bhuvan SISDP v2 water-body polygons.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: lakes.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final props = (lakes[index]['properties'] as Map?) ?? lakes[index];
                      final name = props['name']?.toString() ?? 'Water Body';
                      final district = props['district']?.toString() ?? '';
                      final areaHa = props['area_ha'];
                      final lcCode = props['lc_code']?.toString() ?? '';
                      final flag = (props['trend'] as Map?)?['shrinkage_flag']?.toString() ??
                          props['shrinkage_flag']?.toString() ??
                          'PENDING_GEE';
                      final c = _flagColor(flag);

                      return InkWell(
                        onTap: onSelectLake != null ? () => onSelectLake!(Map<String, dynamic>.from(props)) : null,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                                    ),
                                    Text(
                                      '$district${areaHa != null ? ' • $areaHa ha' : ''}${lcCode.isNotEmpty ? ' • $lcCode' : ''}',
                                      style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: c.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  _flagLabel(flag),
                                  style: TextStyle(color: c, fontSize: 9.5, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sources: ISRO/NRSC Bhuvan SISDP v2 (polygons) • GEE JRC GSW v1.4 & Sentinel-2 MNDWI (time series) • Open-Meteo ERA5 + IMD classes',
            style: TextStyle(color: Colors.white38, fontSize: 9.5),
          ),
        ],
      ),
    );
  }
}
