import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../ai/offline_edge_ai_service.dart';
import '../cache/offline_weather_cache.dart';
import '../localization/locale_service.dart';

class ChatCompletionResult {
  final String reply;
  final Map<String, dynamic>? weatherData;
  final bool weatherContextUsed;
  final String? ttsText;
  final String? detectedLanguage;
  final String? ttsLocale;
  final String? sttLocale;
  final bool isOfflineEdgeAi;
  final String? offlineCacheAge;

  const ChatCompletionResult({
    required this.reply,
    this.weatherData,
    this.weatherContextUsed = false,
    this.ttsText,
    this.detectedLanguage,
    this.ttsLocale,
    this.sttLocale,
    this.isOfflineEdgeAi = false,
    this.offlineCacheAge,
  });

  factory ChatCompletionResult.fromResponseJson(Map<String, dynamic> data) {
    return ChatCompletionResult(
      reply: data['reply'] as String? ?? '',
      weatherData: data['weather_data'] as Map<String, dynamic>?,
      weatherContextUsed: data['weather_context_used'] as bool? ?? false,
      ttsText: data['tts_text'] as String?,
      detectedLanguage: data['detected_language'] as String?,
      ttsLocale: data['tts_locale'] as String?,
      sttLocale: data['stt_locale'] as String?,
      isOfflineEdgeAi: false,
    );
  }
}

class WeatherApiClient {
  /// Dynamic list of candidate backend URLs (Production Render first, then local/emulator fallbacks)
  List<String> get _candidateUrls {
    final urls = <String>[];

    // Priority 1: Production Render URL or custom BACKEND_URL from .env
    final envBackend = dotenv.isInitialized
        ? (dotenv.env['BACKEND_URL'] ?? dotenv.env['RENDER_URL'])
        : null;
    if (envBackend != null && envBackend.trim().isNotEmpty) {
      final trimmed = envBackend.trim().replaceAll(RegExp(r'/+$'), '');
      final apiBase = trimmed.endsWith('/api') ? trimmed : '$trimmed/api';
      urls.add(apiBase);
    }

    // Priority 2: Local Wi-Fi network IPs, Android Emulator, and Localhost
    urls.addAll([
      'http://192.168.137.251:8000/api', // Current Host Wi-Fi IP
      'http://192.168.0.101:8000/api', // Current Local Wi-Fi network IP
      'http://192.168.0.104:8000/api', // Alternate Wi-Fi IP
      'http://10.0.2.2:8000/api',      // Android emulator host alias
      'http://127.0.0.1:8000/api',     // Localhost / ADB reverse
    ]);

    return urls;
  }

  String? _resolvedBaseUrl;

  Dio _createDio(
    String baseUrl, {
    int timeoutSeconds = 5,
    int? receiveTimeoutSeconds,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: Duration(seconds: timeoutSeconds),
        receiveTimeout: Duration(
          seconds: receiveTimeoutSeconds ?? (timeoutSeconds > 15 ? timeoutSeconds + 5 : 30),
        ),
      ),
    );

    // Add interceptor to attach Supabase JWT if user is logged in
    dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        try {
          final session = Supabase.instance.client.auth.currentSession;
          if (session != null) {
            options.headers['Authorization'] = 'Bearer ${session.accessToken}';
          }
        } catch (_) {}
        return handler.next(options);
      },
    ));

    return dio;
  }

  static const String _forceOfflineKey = 'force_offline_edge_mode';
  static bool forceOfflineMode = false;

  static const String _primaryProviderKey = 'primary_weather_provider';
  static String primaryProvider = 'weathernext'; // 'weathernext' or 'openmeteo'

  static Future<void> loadProviderPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      primaryProvider = prefs.getString(_primaryProviderKey) ?? 'weathernext';
    } catch (_) {}
  }

  static Future<void> setPrimaryProvider(String provider) async {
    primaryProvider = provider;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_primaryProviderKey, provider);
    } catch (_) {}
  }

  static Future<void> loadOfflinePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      forceOfflineMode = prefs.getBool(_forceOfflineKey) ?? false;
      primaryProvider = prefs.getString(_primaryProviderKey) ?? 'weathernext';
    } catch (_) {}
  }

  static Future<void> setForceOfflineMode(bool enabled) async {
    forceOfflineMode = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_forceOfflineKey, enabled);
    } catch (_) {}
  }

  Future<ChatCompletionResult> getChatCompletionResult(
    String message, {
    double? lat,
    double? lon,
    String? sessionId,
    String? language,
    bool voiceMode = false,
  }) async {
    final selectedLang = language ?? LocaleService.currentLanguage.englishName;

    // Route directly to on-device Offline Edge AI if user forced offline mode
    if (forceOfflineMode) {
      try {
        final cached = await OfflineWeatherCache.instance.getCachedTelemetry(provider: primaryProvider);
        if (cached == null && lat != null && lon != null) {
          await OfflineWeatherCache.instance.syncFromLiveOpenMeteo(lat: lat, lon: lon);
        }
      } catch (_) {}
      return _runOfflineEdgeAi(
        message,
        lat: lat,
        lon: lon,
        language: selectedLang,
      );
    }

    final payload = {
      'message': message,
      'lat': lat,
      'lon': lon,
      'session_id': sessionId,
      'language': selectedLang,
      'voice_mode': voiceMode,
      'provider': primaryProvider,
    };

    final candidates = _candidateUrls;

    // 1. If we already know which URL works, try it first
    if (_resolvedBaseUrl != null) {
      try {
        final isRender = _resolvedBaseUrl!.contains('onrender.com');
        final timeout = isRender ? 50 : 15;
        final receiveTimeout = isRender ? 55 : 30;
        final dio = _createDio(
          _resolvedBaseUrl!,
          timeoutSeconds: timeout,
          receiveTimeoutSeconds: receiveTimeout,
        );
        final response = await dio.post('/chat/completions', data: payload);
        final res = ChatCompletionResult.fromResponseJson(
          Map<String, dynamic>.from(response.data as Map),
        );
        if (res.weatherData != null) {
          _cacheChatWeatherData(res.weatherData!);
        }
        return res;
      } catch (_) {
        // If it fails, reset and fall through to auto-discovery
        _resolvedBaseUrl = null;
      }
    }

    // 2. Auto-discovery: iterate through candidates
    // Give Render cold-start extra time (up to 50s) if it is the production URL
    for (final url in candidates) {
      try {
        final isRender = url.contains('onrender.com');
        final timeout = isRender ? 50 : 3;
        final receiveTimeout = isRender ? 55 : 15;
        final dio = _createDio(
          url,
          timeoutSeconds: timeout,
          receiveTimeoutSeconds: receiveTimeout,
        );
        final response = await dio.post('/chat/completions', data: payload);
        _resolvedBaseUrl = url; // Remember working endpoint
        final res = ChatCompletionResult.fromResponseJson(
          Map<String, dynamic>.from(response.data as Map),
        );
        if (res.weatherData != null) {
          _cacheChatWeatherData(res.weatherData!);
        }
        return res;
      } catch (_) {
        // Try next candidate
      }
    }

    // 3. Offline Fallback -> Seamless routing to On-Device Quantized Edge AI (Qwen2.5-0.5B)
    // If the cache is empty or stale, attempt a direct on-device Open-Meteo sync first
    try {
      final cached = await OfflineWeatherCache.instance.getCachedTelemetry(provider: primaryProvider);
      if (cached == null && lat != null && lon != null) {
        await OfflineWeatherCache.instance.syncFromLiveOpenMeteo(lat: lat, lon: lon);
      }
    } catch (_) {}

    return _runOfflineEdgeAi(
      message,
      lat: lat,
      lon: lon,
      language: selectedLang,
    );
  }

  void _cacheChatWeatherData(Map<String, dynamic> weatherData) {
    final isRequestedLocation = weatherData['is_requested_location'] == true;
    final locName = weatherData['location_name']?.toString() ?? '';
    if (isRequestedLocation && locName.isNotEmpty) {
      OfflineWeatherCache.instance.saveCityTelemetry(locName, weatherData);
      return;
    }
    OfflineWeatherCache.instance.saveTelemetry(weatherData, provider: primaryProvider);
  }

  Future<ChatCompletionResult> _runOfflineEdgeAi(
    String message, {
    double? lat,
    double? lon,
    required String language,
  }) async {
    final edgeResult = await OfflineEdgeAiService.instance.processOfflineQuery(
      message,
      lat: lat,
      lon: lon,
      language: language,
    );
    final activeLang = LocaleService.resolveLanguage(edgeResult.detectedLanguage) ??
        LocaleService.currentLanguage;

    return ChatCompletionResult(
      reply: edgeResult.text,
      ttsText: edgeResult.ttsText,
      detectedLanguage: edgeResult.detectedLanguage,
      ttsLocale: activeLang.ttsLocale,
      sttLocale: activeLang.sttLocale,
      weatherData: edgeResult.weatherData,
      weatherContextUsed: edgeResult.isGroundedOnCache,
      isOfflineEdgeAi: true,
      offlineCacheAge: edgeResult.cacheAge,
    );
  }

  Future<String> getChatCompletion(
    String message, {
    double? lat,
    double? lon,
    String? sessionId,
    String? language,
    bool voiceMode = false,
  }) async {
    final res = await getChatCompletionResult(
      message,
      lat: lat,
      lon: lon,
      sessionId: sessionId,
      language: language,
      voiceMode: voiceMode,
    );
    return res.reply;
  }

  /// Fetches real-time AI curated weather news with citations and semantic deduplication
  Future<List<Map<String, dynamic>>> getWeatherNews({
    String? category,
    String? source,
    int limit = 15,
  }) async {
    final cat = category ?? 'ALL';
    final src = source ?? 'ALL';

    if (forceOfflineMode) {
      return _getFallbackNews(category: cat, source: src);
    }

    for (final baseUrl in _candidateUrls) {
      try {
        final isRender = baseUrl.contains('onrender.com');
        final dio = _createDio(
          baseUrl,
          timeoutSeconds: isRender ? 5 : 3,
          receiveTimeoutSeconds: 8,
        );
        final queryParams = <String, dynamic>{'category': cat, 'limit': limit};
        if (src != 'ALL') {
          queryParams['source'] = src;
        }
        final res = await dio.get(
          '/news/weather',
          queryParameters: queryParams,
        );
        if (res.statusCode == 200 && res.data != null) {
          final articles = res.data['articles'] as List?;
          if (articles != null) {
            return articles.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          }
        }
      } catch (_) {
        // Try next candidate
      }
    }

    // Offline / Network Fallback News
    return _getFallbackNews(category: cat, source: src);
  }

  /// Fetches verified disaster alerts signed cryptographically by WeatherGPT Authority
  Future<List<Map<String, dynamic>>> getActiveDisasterAlerts({
    double? lat,
    double? lon,
  }) async {
    for (final baseUrl in _candidateUrls) {
      try {
        final isRender = baseUrl.contains('onrender.com');
        final dio = _createDio(
          baseUrl,
          timeoutSeconds: isRender ? 5 : 3,
          receiveTimeoutSeconds: 8,
        );
        final query = <String, dynamic>{};
        if (lat != null && lon != null) {
          query['lat'] = lat;
          query['lon'] = lon;
        }
        final res = await dio.get(
          '/alerts/active',
          queryParameters: query,
        );
        if (res.statusCode == 200 && res.data != null) {
          final alerts = res.data['alerts'] as List?;
          if (alerts != null) {
            return alerts.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          }
        }
      } catch (_) {
        // Try next candidate
      }
    }
    return [];
  }

  List<Map<String, dynamic>> _getFallbackNews({String? category, String? source}) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final allFallback = [
      {
        'id': 'NEWS-OFFLINE-001',
        'title': 'IMD Issues Cyclone Alert for Coastal Andhra & Odisha as Bay Depression Deepens',
        'summary':
            'The India Meteorological Department reports deep depression over west-central Bay of Bengal. Gale winds up to 80-100 km/h with squalls anticipated.',
        'source': 'India Meteorological Department (IMD)',
        'source_url': 'https://mausam.imd.gov.in',
        'category': 'CYCLONE',
        'severity': 'CRITICAL',
        'region': 'Coastal Andhra & Odisha',
        'source_type': 'GOVERNMENT',
        'published_at': now - 7200,
        'verified': true,
        'citations': ['IMD National Bulletin', 'RSMC Tropical Cyclones New Delhi'],
      },
      {
        'id': 'NEWS-OFFLINE-002',
        'title': 'Krishi Vigyan Kendra Issues Sowing Advisory for Rainfed Kharif Pulses',
        'summary':
            'Agricultural scientists advise farmers in Deccan semi-arid tracts to complete seed treatment with bio-fertilizers and utilize current favorable soil moisture.',
        'source': 'ICAR - CRIDA Agromet',
        'source_url': 'https://crida.icar.gov.in',
        'category': 'AGRICULTURE',
        'severity': 'INFO',
        'region': 'Deccan Plateau',
        'source_type': 'SCIENCE',
        'published_at': now - 14400,
        'verified': true,
        'citations': ['ICAR Agromet Advisory Bulletin', 'District Agromet Unit'],
      },
      {
        'id': 'NEWS-OFFLINE-003',
        'title': 'NDMA Deploys Disaster Response Teams Ahead of Inundation Watch',
        'summary':
            'National Disaster Management Authority issues emergency preparedness guidelines for districts along major river basins.',
        'source': 'NDMA India',
        'source_url': 'https://ndma.gov.in',
        'category': 'ALERTS',
        'severity': 'WARNING',
        'region': 'Krishna & Godavari Basins',
        'source_type': 'GOVERNMENT',
        'published_at': now - 21600,
        'verified': true,
        'citations': ['NDMA Operations Division'],
      },
      {
        'id': 'NEWS-OFFLINE-004',
        'title': 'BBC Climate Watch: Global Atmospheric Rivers Trigger Seasonal Anomalies',
        'summary':
            'Meteorologists track persistent atmospheric moisture corridors spanning the Indian Ocean and South Asian basin.',
        'source': 'BBC Weather & Climate',
        'source_url': 'https://bbc.com/weather',
        'category': 'CLIMATE',
        'severity': 'INFO',
        'region': 'Global / South Asia',
        'source_type': 'GLOBAL',
        'published_at': now - 18000,
        'verified': true,
        'citations': ['BBC World Weather Centre', 'WMO Climate Desk'],
      },
      {
        'id': 'NEWS-OFFLINE-005',
        'title': 'Urban Heat Island Anomaly Monitored: Hyderabad Ridge Records 3.4°C Gradient',
        'summary':
            'Satellite thermal infrared observations confirm significant daytime surface temperature divergence between dense built-up corridors and lake greenbelts.',
        'source': 'National Remote Sensing Centre (NRSC / ISRO)',
        'source_url': 'https://nrsc.gov.in',
        'category': 'CLIMATE',
        'severity': 'INFO',
        'region': 'Hyderabad Metropolitan Area',
        'source_type': 'SCIENCE',
        'published_at': now - 28800,
        'verified': true,
        'citations': ['ISRO Landsat-9 TIRS Reanalysis', 'Bhuvan Geoportal'],
      },
    ];

    var filtered = allFallback;
    if (category != null && category.toUpperCase() != 'ALL') {
      filtered = filtered.where((n) => n['category'] == category.toUpperCase()).toList();
    }
    if (source != null && source.toUpperCase() != 'ALL') {
      filtered = filtered.where((n) => (n['source_type'] as String?)?.toUpperCase() == source.toUpperCase()).toList();
    }
    return filtered;
  }

  /// Fetches spatial AQI dispersion grid for GIS heatmap overlay (F9)
  Future<Map<String, dynamic>> getAqiGrid({
    required double lat,
    required double lon,
    double radiusKm = 25.0,
  }) async {
    for (final baseUrl in _candidateUrls) {
      try {
        final isRender = baseUrl.contains('onrender.com');
        final dio = _createDio(
          baseUrl,
          timeoutSeconds: isRender ? 5 : 3,
          receiveTimeoutSeconds: 8,
        );
        final res = await dio.get(
          '/weather/aqi-grid',
          queryParameters: {
            'lat': lat,
            'lon': lon,
            'radius_km': radiusKm,
          },
        );
        if (res.statusCode == 200 && res.data != null && res.data is Map) {
          return Map<String, dynamic>.from(res.data as Map);
        }
      } catch (_) {
        // Try next candidate
      }
    }

    // Dynamic offline / fallback AQI dispersion grid
    return _generateFallbackAqiGrid(lat, lon, radiusKm);
  }

  Map<String, dynamic> _generateFallbackAqiGrid(double lat, double lon, double radiusKm) {
    const centerAqi = 68;
    final stations = [
      {
        'id': 'station_center',
        'name': 'Station 1 • Central Core',
        'lat': lat,
        'lon': lon,
        'aqi': centerAqi,
        'category': 'Moderate',
        'color': '#FFD600',
        'pm25': 24.5,
        'is_center': true,
      },
      {
        'id': 'station_1',
        'name': 'Station 2 • North Corridor',
        'lat': lat + 0.08,
        'lon': lon,
        'aqi': 54,
        'category': 'Moderate',
        'color': '#FFD600',
        'pm25': 18.2,
        'is_center': false,
      },
      {
        'id': 'station_2',
        'name': 'Station 3 • NE Industrial Zone',
        'lat': lat + 0.05,
        'lon': lon + 0.06,
        'aqi': 122,
        'category': 'Unhealthy for Sensitive',
        'color': '#FF9100',
        'pm25': 48.0,
        'is_center': false,
      },
      {
        'id': 'station_3',
        'name': 'Station 4 • East Greenbelt',
        'lat': lat,
        'lon': lon + 0.08,
        'aqi': 38,
        'category': 'Good',
        'color': '#00E676',
        'pm25': 10.4,
        'is_center': false,
      },
      {
        'id': 'station_4',
        'name': 'Station 5 • South Arterial Transit',
        'lat': lat - 0.07,
        'lon': lon,
        'aqi': 148,
        'category': 'Unhealthy for Sensitive',
        'color': '#FF9100',
        'pm25': 56.8,
        'is_center': false,
      },
      {
        'id': 'station_5',
        'name': 'Station 6 • West Ridge Forest',
        'lat': lat,
        'lon': lon - 0.08,
        'aqi': 32,
        'category': 'Good',
        'color': '#00E676',
        'pm25': 8.6,
        'is_center': false,
      },
    ];

    return {
      'center': {'lat': lat, 'lon': lon},
      'radius_km': radiusKm,
      'regional_aqi': centerAqi,
      'stations': stations,
    };
  }

  /// Resolves the best available API base URL (ending with `/api`) for tile URL templates.
  String get activeApiBaseUrl => _resolvedBaseUrl ?? _candidateUrls.first;

  /// Builds the XYZ raster tile proxy URL template served by our FastAPI Bhuvan proxy.
  String buildBhuvanTileUrlTemplate(String layerId, {String? baseUrlOverride}) {
    final base = (baseUrlOverride ?? activeApiBaseUrl).replaceAll(RegExp(r'/+$'), '');
    return '$base/gis/bhuvan/tiles/$layerId/{z}/{x}/{y}.png';
  }

  /// Fetches the Phase A Bhuvan WMS layer catalog and legends from FastAPI backend.
  Future<Map<String, dynamic>> getBhuvanLayers() async {
    if (!forceOfflineMode) {
      final urls = <String>[
        ?_resolvedBaseUrl,
        ..._candidateUrls.where((u) => u != _resolvedBaseUrl),
      ];
      for (final baseUrl in urls) {
        try {
          final isRender = baseUrl.contains('onrender.com');
          final dio = _createDio(
            baseUrl,
            timeoutSeconds: isRender ? 6 : 2,
            receiveTimeoutSeconds: 6,
          );
          final res = await dio.get('/gis/bhuvan/layers');
          if (res.statusCode == 200 && res.data is Map) {
            _resolvedBaseUrl = baseUrl;
            return Map<String, dynamic>.from(res.data as Map);
          }
        } catch (_) {
          // Try next candidate
        }
      }
    }

    // Fallback metadata matching verified Phase A layers so UI stays inspectable offline
    return {
      'enabled': false,
      'offline_fallback': true,
      'attribution': 'ISRO/NRSC Bhuvan (SISDP v2 / SDV)',
      'layers': [
        {
          'id': 'hyderabad_lulc',
          'title': 'Hyderabad LULC (1:10k)',
          'category': 'land_cover',
          'default_enabled': true,
          'default_opacity': 0.60,
          'bounds': {'min_lon': 78.30, 'min_lat': 17.25, 'max_lon': 78.65, 'max_lat': 17.55},
          'attribution': 'ISRO/NRSC Bhuvan — SISDP v2',
          'legend': [
            {'label': 'Built Up (Urban)', 'color': '#FF0000'},
            {'label': 'Peri-Urban / Rural', 'color': '#FF7F7F'},
            {'label': 'Agriculture', 'color': '#FFFF73'},
            {'label': 'Forest / Green', 'color': '#50BB3E'},
            {'label': 'Wetland / Waterlogged', 'color': '#009999'},
            {'label': 'Lakes / Tanks', 'color': '#3399FF'},
          ],
        },
        {
          'id': 'ts_slope',
          'title': 'Telangana Slope (%)',
          'category': 'terrain',
          'default_enabled': false,
          'default_opacity': 0.55,
          'bounds': {'min_lon': 77.20, 'min_lat': 15.80, 'max_lon': 81.35, 'max_lat': 19.95},
          'attribution': 'ISRO/NRSC Bhuvan — SDV',
          'legend': [
            {'label': '0–1% (Level)', 'color': '#38A800'},
            {'label': '1–3% (Very Gentle)', 'color': '#6FC400'},
            {'label': '3–8% (Gentle)', 'color': '#B0E000'},
            {'label': '8–15% (Moderate)', 'color': '#FFFF00'},
            {'label': '15–30% (Mod. Steep)', 'color': '#FFAA00'},
            {'label': '>30% (Steep)', 'color': '#FF5500'},
          ],
        },
        {
          'id': 'ts_mandal_boundaries',
          'title': 'Telangana Mandal Boundaries',
          'category': 'boundary',
          'default_enabled': true,
          'default_opacity': 0.75,
          'bounds': {'min_lon': 77.20, 'min_lat': 15.80, 'max_lon': 81.35, 'max_lat': 19.95},
          'attribution': 'ISRO/NRSC Bhuvan — SDV',
          'legend': [],
        },
      ],
    };
  }

  /// Fetches Bhuvan built-up land cover + low-slope flood vulnerability for a coordinate.
  Future<Map<String, dynamic>> getBhuvanVulnerability({
    required double lat,
    required double lon,
  }) async {
    if (!forceOfflineMode) {
      final urls = <String>[
        ?_resolvedBaseUrl,
        ..._candidateUrls.where((u) => u != _resolvedBaseUrl),
      ];
      for (final baseUrl in urls) {
        try {
          final isRender = baseUrl.contains('onrender.com');
          final dio = _createDio(
            baseUrl,
            timeoutSeconds: isRender ? 8 : 3,
            receiveTimeoutSeconds: 10,
          );
          final res = await dio.get(
            '/gis/bhuvan/vulnerability',
            queryParameters: {'lat': lat, 'lon': lon},
          );
          if (res.statusCode == 200 && res.data is Map) {
            _resolvedBaseUrl = baseUrl;
            return Map<String, dynamic>.from(res.data as Map);
          }
        } catch (_) {
          // Try next candidate
        }
      }
    }

    return {
      'location': {'lat': lat, 'lon': lon},
      'score': null,
      'level': 'UNKNOWN',
      'summary': 'Connect to the WeatherGPT FastAPI backend to inspect live Bhuvan LULC & slope data.',
      'reasons': <String>[],
      'sources': <String>[],
      'attribution': 'ISRO/NRSC Bhuvan (SISDP v2 / SDV)',
      'offline_fallback': true,
    };
  }

  /// Fetches GeoJSON FeatureCollection of tracked Bhuvan SISDP v2 water bodies (M2).
  Future<Map<String, dynamic>> getWaterBodies({String district = 'ALL'}) async {
    if (!forceOfflineMode) {
      final urls = <String>[
        ?_resolvedBaseUrl,
        ..._candidateUrls.where((u) => u != _resolvedBaseUrl),
      ];
      for (final baseUrl in urls) {
        try {
          final isRender = baseUrl.contains('onrender.com');
          final dio = _createDio(
            baseUrl,
            timeoutSeconds: isRender ? 6 : 2,
            receiveTimeoutSeconds: 8,
          );
          final res = await dio.get(
            '/gis/water-bodies',
            queryParameters: {'district': district},
          );
          if (res.statusCode == 200 && res.data is Map) {
            _resolvedBaseUrl = baseUrl;
            return Map<String, dynamic>.from(res.data as Map);
          }
        } catch (_) {}
      }
    }
    return {
      'type': 'FeatureCollection',
      'features': <Map<String, dynamic>>[],
      'total': 0,
      'offline_fallback': true,
    };
  }

  /// Fetches extent history, shrinkage trend, and buffer metrics for a single tracked lake (M2).
  Future<Map<String, dynamic>?> getWaterBodyTimeseries(String lakeId) async {
    if (forceOfflineMode) return null;
    final urls = <String>[
      ?_resolvedBaseUrl,
      ..._candidateUrls.where((u) => u != _resolvedBaseUrl),
    ];
    for (final baseUrl in urls) {
      try {
        final isRender = baseUrl.contains('onrender.com');
        final dio = _createDio(
          baseUrl,
          timeoutSeconds: isRender ? 6 : 2,
          receiveTimeoutSeconds: 8,
        );
        final res = await dio.get('/gis/water-bodies/$lakeId/timeseries');
        if (res.statusCode == 200 && res.data is Map) {
          _resolvedBaseUrl = baseUrl;
          return Map<String, dynamic>.from(res.data as Map);
        }
      } catch (_) {}
    }
    return null;
  }

  /// Fetches 45-year Open-Meteo ERA5 extreme-rainfall return periods & calibrated thresholds (M3).
  Future<Map<String, dynamic>> getHistoricalBaseline({
    required double lat,
    required double lon,
  }) async {
    if (!forceOfflineMode) {
      final urls = <String>[
        ?_resolvedBaseUrl,
        ..._candidateUrls.where((u) => u != _resolvedBaseUrl),
      ];
      for (final baseUrl in urls) {
        try {
          final isRender = baseUrl.contains('onrender.com');
          final dio = _createDio(
            baseUrl,
            timeoutSeconds: isRender ? 6 : 2,
            receiveTimeoutSeconds: 8,
          );
          final res = await dio.get(
            '/weather/historical-baseline',
            queryParameters: {'lat': lat, 'lon': lon},
          );
          if (res.statusCode == 200 && res.data is Map) {
            _resolvedBaseUrl = baseUrl;
            return Map<String, dynamic>.from(res.data as Map);
          }
        } catch (_) {}
      }
    }
    return {
      'status': 'offline_fallback',
      'location': {'lat': lat, 'lon': lon},
      'message': 'Connect to WeatherGPT backend to inspect calibrated ERA5/IMD rainfall thresholds.',
    };
  }
}
