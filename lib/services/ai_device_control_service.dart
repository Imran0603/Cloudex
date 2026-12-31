import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'ai_web_search_service.dart';

class AiDeviceLocation {
  final double lat;
  final double lng;
  final double accuracy;
  final String displayName;
  final String city;
  final String country;

  const AiDeviceLocation({
    required this.lat,
    required this.lng,
    this.accuracy = 0,
    this.displayName = '',
    this.city = '',
    this.country = '',
  });

  String get googleMapsUrl =>
      'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
}

class AiDeviceControlOutcome {
  final String actionSummary;
  final String contextForAi;
  final List<AiRichMediaCard> mediaCards;

  const AiDeviceControlOutcome({
    required this.actionSummary,
    required this.contextForAi,
    this.mediaCards = const [],
  });
}

/// Dart client for Native Android GPS Location & Safe Phone Control
/// (`MethodChannel('com.bytex.cloudex/device_agent')`).
class AiDeviceControlService {
  AiDeviceControlService._();
  static final AiDeviceControlService instance = AiDeviceControlService._();

  static const MethodChannel _ch = MethodChannel('com.bytex.cloudex/device_agent');

  AiDeviceLocation? _lastLocation;
  DateTime? _lastLocationAt;

  /// Fetches real GPS/Network location + reverse-geocoded address (Nominatim).
  Future<AiDeviceLocation?> getCurrentLocation({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _lastLocation != null &&
        _lastLocationAt != null &&
        DateTime.now().difference(_lastLocationAt!) < const Duration(minutes: 5)) {
      return _lastLocation;
    }
    try {
      final raw = await _ch.invokeMethod<dynamic>('getCurrentLocation');
      if (raw is! Map || raw['ok'] != true) return null;
      final lat = (raw['lat'] as num?)?.toDouble();
      final lng = (raw['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) return null;
      final acc = (raw['accuracy'] as num?)?.toDouble() ?? 0;

      String display = '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
      String city = '';
      String country = '';
      try {
        final rev = await http
            .get(
              Uri.parse(
                'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=$lat&lon=$lng',
              ),
              headers: const {
                'Accept': 'application/json',
                'User-Agent': 'CloudeX-AI/1.0 (+https://cloudex.bytex.work)',
              },
            )
            .timeout(const Duration(seconds: 3));
        if (rev.statusCode == 200) {
          final data = jsonDecode(rev.body);
          if (data is Map) {
            final dName = (data['display_name'] ?? '').toString().trim();
            if (dName.isNotEmpty) display = dName;
            final addr = data['address'];
            if (addr is Map) {
              city = (addr['city'] ??
                      addr['town'] ??
                      addr['suburb'] ??
                      addr['state'] ??
                      '')
                  .toString()
                  .trim();
              country = (addr['country'] ?? '').toString().trim();
            }
          }
        }
      } catch (_) {}

      final loc = AiDeviceLocation(
        lat: lat,
        lng: lng,
        accuracy: acc,
        displayName: display,
        city: city,
        country: country,
      );
      _lastLocation = loc;
      _lastLocationAt = DateTime.now();
      return loc;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> getDeviceStatus() async {
    try {
      final raw = await _ch.invokeMethod<dynamic>('getDeviceStatus');
      if (raw is Map) return Map<String, dynamic>.from(raw);
    } catch (_) {}
    return const {};
  }

  Future<bool> setFlashlight(bool on) async {
    try {
      return await _ch.invokeMethod<bool>('setFlashlight', {'on': on}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setVolume(int percent) async {
    try {
      final raw = await _ch.invokeMethod<dynamic>(
        'setVolume',
        {'percent': percent.clamp(0, 100)},
      );
      return raw is Map && raw['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setAlarm(int hour, int minute, {String label = 'CloudeX AI'}) async {
    try {
      return await _ch.invokeMethod<bool>('setAlarm', {
            'hour': hour,
            'minute': minute,
            'label': label,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setTimer(int seconds, {String label = 'CloudeX AI'}) async {
    try {
      return await _ch.invokeMethod<bool>('setTimer', {
            'seconds': seconds,
            'label': label,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openApp(String appName) async {
    try {
      return await _ch.invokeMethod<bool>('openApp', {'appName': appName}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openSettings(String panel) async {
    try {
      return await _ch.invokeMethod<bool>('openSettings', {'panel': panel}) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> dialNumber(String phone) async {
    try {
      return await _ch.invokeMethod<bool>('dialNumber', {'phone': phone}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Detects and executes live GPS Location queries or safe Android Phone Control
  /// commands directly from the user's natural Malay/English prompt.
  Future<AiDeviceControlOutcome?> tryHandlePrompt(String prompt) async {
    final lower = prompt.toLowerCase().trim();

    // 1. Live User GPS Location ("lokasi aku", "kat mana aku", "dekat sini", "nearby")
    if (RegExp(
      r'\b(lokasi aku|lokasi saya|kat mana aku|di mana aku|di mana saya|my location|where am i|dekat aku|dekat sini|berdekatan aku|berdekatan saya|nearby|around me)\b',
    ).hasMatch(lower)) {
      final loc = await getCurrentLocation();
      if (loc != null) {
        final shortTitle = loc.city.isNotEmpty ? loc.city : 'Lokasi Semasa Anda';
        return AiDeviceControlOutcome(
          actionSummary: 'Lokasi GPS diperoleh ($shortTitle)',
          contextForAi:
              'Lokasi GPS Semasa Pengguna: ${loc.displayName} (Bandar: ${loc.city}, Negara: ${loc.country}, Koordinat: ${loc.lat.toStringAsFixed(5)}, ${loc.lng.toStringAsFixed(5)}). Gunakan lokasi sebenar ini untuk menjawab soalan pengguna.',
          mediaCards: [
            AiRichMediaCard(
              type: 'location',
              title: shortTitle,
              subtitle: loc.displayName,
              url: loc.googleMapsUrl,
              lat: loc.lat,
              lng: loc.lng,
            ),
          ],
        );
      }
    }

    // 2. Flashlight / Lampu Suluh
    if (RegExp(r'\b(lampu suluh|flashlight|torch)\b').hasMatch(lower)) {
      final turnOff = RegExp(r'\b(tutup|padam|off|mati)\b').hasMatch(lower);
      final ok = await setFlashlight(!turnOff);
      if (ok) {
        final state = turnOff ? 'dimatikan' : 'dihidupkan';
        return AiDeviceControlOutcome(
          actionSummary: 'Lampu suluh $state',
          contextForAi: 'Tindakan Telefon Berjaya: Lampu suluh (flashlight) telah $state.',
        );
      }
    }

    // 3. Volume Control ("volume 60%", "kuatkan bunyi", "senyapkan phone")
    if (RegExp(r'\b(volume|bunyi|suara phone|mute|senyap)\b').hasMatch(lower)) {
      final pctM = RegExp(r'(\d{1,3})\s*%?').firstMatch(lower);
      int? targetPct;
      if (RegExp(r'\b(mute|senyap|bisu)\b').hasMatch(lower)) {
        targetPct = 0;
      } else if (pctM != null) {
        targetPct = int.tryParse(pctM.group(1)!)?.clamp(0, 100);
      } else if (RegExp(r'\b(penuh|max|maksimum)\b').hasMatch(lower)) {
        targetPct = 100;
      } else if (RegExp(r'\b(separuh|half)\b').hasMatch(lower)) {
        targetPct = 50;
      }
      if (targetPct != null) {
        final ok = await setVolume(targetPct);
        if (ok) {
          return AiDeviceControlOutcome(
            actionSummary: 'Volume ditetapkan ke $targetPct%',
            contextForAi: 'Tindakan Telefon Berjaya: Volume media telefon ditetapkan ke $targetPct%.',
          );
        }
      }
    }

    // 4. Set Alarm ("set alarm 6:30", "penggera 7 pagi")
    final alarmM = RegExp(
      r'(?:set|pasang|buat)\s+(?:alarm|penggera)\s+(?:pukul\s+)?(\d{1,2})(?:[:.](\d{2}))?\s*(pagi|ptg|petang|mlm|malam|am|pm)?',
      caseSensitive: false,
    ).firstMatch(lower);
    if (alarmM != null) {
      var h = int.tryParse(alarmM.group(1)!) ?? 7;
      final m = int.tryParse(alarmM.group(2) ?? '0') ?? 0;
      final suffix = (alarmM.group(3) ?? '').toLowerCase();
      if ((suffix == 'pm' || suffix == 'ptg' || suffix == 'petang' || suffix == 'mlm' || suffix == 'malam') &&
          h < 12) {
        h += 12;
      } else if ((suffix == 'am' || suffix == 'pagi') && h == 12) {
        h = 0;
      }
      final ok = await setAlarm(h.clamp(0, 23), m.clamp(0, 59));
      if (ok) {
        final hh = h.toString().padLeft(2, '0');
        final mm = m.toString().padLeft(2, '0');
        return AiDeviceControlOutcome(
          actionSummary: 'Penggera $hh:$mm ditetapkan',
          contextForAi: 'Tindakan Telefon Berjaya: Penggera telefon ditetapkan pada $hh:$mm.',
        );
      }
    }

    // 5. Set Timer ("set timer 5 minit", "timer 30 saat")
    final timerM = RegExp(
      r'(?:set|pasang|buat)\s+(?:timer|pemasa)\s+(\d+)\s*(saat|sec|seconds?|minit|min|minutes?|jam|hours?)',
      caseSensitive: false,
    ).firstMatch(lower);
    if (timerM != null) {
      final val = int.tryParse(timerM.group(1)!) ?? 1;
      final unit = timerM.group(2)!.toLowerCase();
      final secs = unit.startsWith('jam') || unit.startsWith('h')
          ? val * 3600
          : (unit.startsWith('m') ? val * 60 : val);
      final ok = await setTimer(secs);
      if (ok) {
        return AiDeviceControlOutcome(
          actionSummary: 'Timer $val $unit ditetapkan',
          contextForAi: 'Tindakan Telefon Berjaya: Pemasa (timer) $val $unit telah ditetapkan.',
        );
      }
    }

    // 6. Open Installed App ("buka whatsapp", "open youtube", "buka kamera")
    final openAppM = RegExp(
      r'\b(?:buka|open|launch)\s+(whatsapp|youtube|google maps|maps|peta|chrome|telegram|instagram|tiktok|spotify|gmail|kamera|camera|kalkulator|calculator|kalendar|calendar)\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (openAppM != null) {
      final app = openAppM.group(1)!;
      final ok = await openApp(app);
      if (ok) {
        return AiDeviceControlOutcome(
          actionSummary: 'Membuka $app',
          contextForAi: 'Tindakan Telefon Berjaya: Aplikasi $app telah dibuka pada telefon pengguna.',
        );
      }
    }

    // 7. Open System Settings Panel ("buka wifi", "tetapan bluetooth", "buka gps")
    final settingsM = RegExp(
      r'\b(?:buka|open)\s+(?:tetapan\s+|settings?\s+)?(wifi|wi-fi|bluetooth|display|skrin|sound|bunyi|battery|bateri|gps|lokasi)\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (settingsM != null) {
      final panel = settingsM.group(1)!;
      final ok = await openSettings(panel);
      if (ok) {
        return AiDeviceControlOutcome(
          actionSummary: 'Panel $panel dibuka',
          contextForAi: 'Tindakan Telefon Berjaya: Panel tetapan $panel dibuka.',
        );
      }
    }

    // 8. Battery & Device Status ("bateri berapa", "status phone")
    if (RegExp(r'\b(bateri|battery|cas|charging|status phone|status telefon)\b')
        .hasMatch(lower)) {
      final status = await getDeviceStatus();
      if (status.isNotEmpty) {
        final pct = status['batteryPercent'];
        final chg = status['isCharging'] == true ? 'sedang dicas' : 'tidak dicas';
        final vol = status['mediaVolumePercent'];
        final model = status['deviceModel'];
        return AiDeviceControlOutcome(
          actionSummary: 'Bateri $pct% ($chg)',
          contextForAi:
              'Status Telefon Semasa ($model): Bateri $pct% ($chg), Volume Media $vol%, Android SDK ${status['androidSdk']}.',
        );
      }
    }

    return null;
  }
}
