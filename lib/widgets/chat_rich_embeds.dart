import 'dart:convert';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../theme/app_tokens.dart';

const MethodChannel _richEmbedChannel =
    MethodChannel('com.bytex.cloudex/audio_player');

Future<void> _openUrlExternally(String url) async {
  try {
    await _richEmbedChannel.invokeMethod('openExternalUrl', {'url': url});
  } catch (_) {}
}

/// Parsed rich OpenGraph link preview metadata.
class LinkPreviewData {
  final String url;
  final String title;
  final String description;
  final String imageUrl;
  final String proxyImageUrl;
  final String siteName;
  final String domain;

  const LinkPreviewData({
    required this.url,
    required this.title,
    required this.description,
    required this.imageUrl,
    this.proxyImageUrl = '',
    required this.siteName,
    required this.domain,
  });

  String get effectiveImageUrl =>
      proxyImageUrl.isNotEmpty ? proxyImageUrl : imageUrl;
}

/// Extracts the first http(s) or www. URL from a chat message text.
String? extractFirstUrl(String text) {
  final m = RegExp(
    r'(?:https?://|www\.)[^\s<>()]+',
    caseSensitive: false,
  ).firstMatch(text);
  if (m == null) return null;
  var u = m.group(0) ?? '';
  while (u.isNotEmpty && '.,;:!?)]}'.contains(u[u.length - 1])) {
    u = u.substring(0, u.length - 1);
  }
  if (u.isEmpty) return null;
  if (!u.toLowerCase().startsWith('http://') &&
      !u.toLowerCase().startsWith('https://')) {
    u = 'https://$u';
  }
  return u;
}

/// Parsed shared location payload from a chat message body.
class ParsedChatLocation {
  final double lat;
  final double lng;
  final String label;
  final bool isLive;
  final String? durationText;

  const ParsedChatLocation({
    required this.lat,
    required this.lng,
    required this.label,
    this.isLive = false,
    this.durationText,
  });

  static ParsedChatLocation? tryParse(String body) {
    final coordMatch = RegExp(
      r'maps\.google\.com/\?q=(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)',
    ).firstMatch(body);
    if (coordMatch == null) return null;
    final lat = double.tryParse(coordMatch.group(1) ?? '');
    final lng = double.tryParse(coordMatch.group(2) ?? '');
    if (lat == null || lng == null) return null;
    final isLive = body.contains('Live Location');
    String? dur;
    final durMatch = RegExp(r'Live Location \(([^)]+)\)').firstMatch(body);
    if (durMatch != null) dur = durMatch.group(1);
    final firstLine = body.split('\n').first.trim();
    final cleanedLabel = firstLine
        .replaceFirst(RegExp(r'^📍\s*Live Location \([^)]+\)\s*·?\s*'), '')
        .replaceFirst(RegExp(r'^📍\s*Location:\s*'), '')
        .trim();
    return ParsedChatLocation(
      lat: lat,
      lng: lng,
      label: cleanedLabel.isEmpty
          ? '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}'
          : cleanedLabel,
      isLive: isLive,
      durationText: dur,
    );
  }
}

/// Rich auto-fetched link preview card with image thumbnail, title, description, and domain.
class ChatLinkPreviewCard extends StatefulWidget {
  final String url;
  final bool isMe;

  const ChatLinkPreviewCard({
    super.key,
    required this.url,
    required this.isMe,
  });

  static final Map<String, LinkPreviewData?> _cache = {};

  @override
  State<ChatLinkPreviewCard> createState() => _ChatLinkPreviewCardState();
}

class _ChatLinkPreviewCardState extends State<ChatLinkPreviewCard> {
  LinkPreviewData? _data;
  bool _loaded = false;
  bool _useDirectFallback = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ChatLinkPreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _data = null;
      _loaded = false;
      _useDirectFallback = false;
      _load();
    }
  }

  Future<void> _load() async {
    final targetUrl = widget.url;
    final cached = ChatLinkPreviewCard._cache[targetUrl];
    if (cached != null) {
      _data = cached;
      _loaded = true;
      return;
    }
    try {
      final apiUri = Uri.parse(
        'https://cloudex.bytex.work/api/link-preview?url=${Uri.encodeQueryComponent(targetUrl)}',
      );
      final res = await http.get(apiUri).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        if (json is Map<String, dynamic> && json['ok'] == true) {
          final parsed = LinkPreviewData(
            url: json['url']?.toString() ?? targetUrl,
            title: json['title']?.toString() ?? '',
            description: json['description']?.toString() ?? '',
            imageUrl: json['image']?.toString() ?? '',
            proxyImageUrl: json['proxyImage']?.toString() ?? '',
            siteName: json['siteName']?.toString() ?? '',
            domain: json['domain']?.toString() ?? '',
          );
          if (parsed.title.isNotEmpty || parsed.effectiveImageUrl.isNotEmpty) {
            ChatLinkPreviewCard._cache[targetUrl] = parsed;
          }
          if (mounted && widget.url == targetUrl) {
            setState(() {
              _data = parsed;
              _loaded = true;
            });
          }
          return;
        }
      }
    } catch (_) {}
    if (mounted && widget.url == targetUrl) {
      setState(() => _loaded = true);
    }
  }

  Future<void> _openUrl() async {
    await _openUrlExternally(_data?.url ?? widget.url);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = widget.isMe
        ? Colors.black.withValues(alpha: 0.24)
        : (isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.045));
    final borderColor = widget.isMe
        ? Colors.white.withValues(alpha: 0.16)
        : (isDark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.black.withValues(alpha: 0.08));

    if (!_loaded) {
      return Container(
        margin: const EdgeInsets.only(top: 8),
        width: 244,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            const CupertinoActivityIndicator(radius: 8),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                Uri.tryParse(widget.url)?.host.replaceFirst('www.', '') ??
                    'Loading preview…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.isMe
                      ? Colors.white.withValues(alpha: 0.72)
                      : (isDark
                          ? const Color(0xFF9EA4B0)
                          : const Color(0xFF525866)),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_data == null) return const SizedBox.shrink();
    final d = _data!;
    if (d.title.isEmpty && d.effectiveImageUrl.isEmpty) {
      return const SizedBox.shrink();
    }

    final titleColor = widget.isMe
        ? Colors.white
        : (isDark ? Colors.white : const Color(0xFF111318));
    final subColor = widget.isMe
        ? Colors.white.withValues(alpha: 0.78)
        : (isDark ? const Color(0xFF9EA4B0) : const Color(0xFF525866));

    final displayImageUrl = _useDirectFallback
        ? d.imageUrl
        : d.effectiveImageUrl;

    return GestureDetector(
      onTap: _openUrl,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        width: 248,
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (displayImageUrl.isNotEmpty)
              SizedBox(
                width: 248,
                height: 138,
                child: CachedNetworkImage(
                  imageUrl: displayImageUrl,
                  width: 248,
                  height: 138,
                  fit: BoxFit.cover,
                  httpHeaders: const {
                    'User-Agent':
                        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
                  },
                  placeholder: (_, __) => Container(
                    color: Colors.black26,
                    alignment: Alignment.center,
                    child: const CupertinoActivityIndicator(radius: 10),
                  ),
                  errorWidget: (_, __, ___) {
                    if (!_useDirectFallback &&
                        d.proxyImageUrl.isNotEmpty &&
                        d.imageUrl.isNotEmpty &&
                        d.imageUrl != displayImageUrl) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          setState(() => _useDirectFallback = true);
                        }
                      });
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(CupertinoIcons.link, size: 11, color: subColor),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          d.domain.isNotEmpty ? d.domain : d.siteName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: subColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (d.title.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      d.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ],
                  if (d.description.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      d.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: subColor,
                        fontSize: 11.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Native Flutter Slippy-Tile Integrated Map (OpenStreetMap Street + ArcGIS Satellite)
/// with pan, zoom (+/-), center pin, and optional live pulse — runs 100% inside CloudeX.
class CloudexInteractiveMap extends StatefulWidget {
  final double initialLat;
  final double initialLng;
  final double initialZoom;
  final bool interactive;
  final bool isLive;
  final bool showControls;
  final void Function(double lat, double lng)? onCenterChanged;

  const CloudexInteractiveMap({
    super.key,
    required this.initialLat,
    required this.initialLng,
    this.initialZoom = 15,
    this.interactive = true,
    this.isLive = false,
    this.showControls = true,
    this.onCenterChanged,
  });

  @override
  State<CloudexInteractiveMap> createState() => _CloudexInteractiveMapState();
}

class _CloudexInteractiveMapState extends State<CloudexInteractiveMap> {
  late double _lat;
  late double _lng;
  late int _zoom;
  bool _satellite = false;

  static const double _tileSize = 256.0;

  @override
  void initState() {
    super.initState();
    _lat = widget.initialLat.clamp(-85.0, 85.0);
    _lng = widget.initialLng.clamp(-180.0, 180.0);
    _zoom = widget.initialZoom.round().clamp(3, 18);
  }

  @override
  void didUpdateWidget(covariant CloudexInteractiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.interactive &&
        (oldWidget.initialLat != widget.initialLat ||
            oldWidget.initialLng != widget.initialLng)) {
      _lat = widget.initialLat.clamp(-85.0, 85.0);
      _lng = widget.initialLng.clamp(-180.0, 180.0);
    }
  }

  static double _lngToTileX(double lng, int z) {
    return (lng + 180.0) / 360.0 * math.pow(2.0, z);
  }

  static double _latToTileY(double lat, int z) {
    final rad = lat * math.pi / 180.0;
    return (1.0 - math.log(math.tan(rad) + 1.0 / math.cos(rad)) / math.pi) /
        2.0 *
        math.pow(2.0, z);
  }

  static double _tileXToLng(double x, int z) {
    return x / math.pow(2.0, z) * 360.0 - 180.0;
  }

  static double _tileYToLat(double y, int z) {
    final n = math.pi - 2.0 * math.pi * y / math.pow(2.0, z);
    return 180.0 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
  }

  String _tileUrl(int z, int x, int y) {
    final maxTile = 1 << z;
    final wrappedX = ((x % maxTile) + maxTile) % maxTile;
    if (_satellite) {
      return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/$z/$y/$wrappedX';
    }
    return 'https://tile.openstreetmap.org/$z/$wrappedX/$y.png';
  }

  void _panBy(Offset delta) {
    if (!widget.interactive) return;
    final worldX = _lngToTileX(_lng, _zoom) - (delta.dx / _tileSize);
    final worldY = _latToTileY(_lat, _zoom) - (delta.dy / _tileSize);
    final maxTile = math.pow(2.0, _zoom).toDouble();
    final clampedY = worldY.clamp(0.01, maxTile - 0.01);
    final nextLat = _tileYToLat(clampedY, _zoom).clamp(-85.0, 85.0);
    var nextLng = _tileXToLng(worldX, _zoom);
    while (nextLng > 180.0) {
      nextLng -= 360.0;
    }
    while (nextLng < -180.0) {
      nextLng += 360.0;
    }
    setState(() {
      _lat = nextLat;
      _lng = nextLng;
    });
    widget.onCenterChanged?.call(_lat, _lng);
  }

  void _setZoom(int z) {
    final next = z.clamp(3, 18);
    if (next == _zoom) return;
    HapticFeedback.selectionClick();
    setState(() => _zoom = next);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 300.0;
        final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 200.0;
        final centerX = _lngToTileX(_lng, _zoom);
        final centerY = _latToTileY(_lat, _zoom);
        final baseTileX = centerX.floor();
        final baseTileY = centerY.floor();
        final fracX = centerX - baseTileX;
        final fracY = centerY - baseTileY;
        final maxTile = 1 << _zoom;

        final tilesX = (w / _tileSize).ceil() + 2;
        final tilesY = (h / _tileSize).ceil() + 2;
        final halfX = tilesX ~/ 2;
        final halfY = tilesY ~/ 2;

        final tileWidgets = <Widget>[];
        for (int dx = -halfX; dx <= halfX; dx++) {
          for (int dy = -halfY; dy <= halfY; dy++) {
            final tx = baseTileX + dx;
            final ty = baseTileY + dy;
            if (ty < 0 || ty >= maxTile) continue;
            final left = (w / 2.0) + (dx - fracX) * _tileSize;
            final top = (h / 2.0) + (dy - fracY) * _tileSize;
            tileWidgets.add(
              Positioned(
                left: left,
                top: top,
                width: _tileSize + 0.5,
                height: _tileSize + 0.5,
                child: CachedNetworkImage(
                  imageUrl: _tileUrl(_zoom, tx, ty),
                  httpHeaders: const {
                    'User-Agent': 'CloudeXApp/1.0 (https://cloudex.bytex.work)',
                  },
                  fit: BoxFit.cover,
                  fadeInDuration: const Duration(milliseconds: 120),
                  placeholder: (_, __) => Container(
                    color: const Color(0xFF1A2230),
                  ),
                  errorWidget: (_, __, ___) => Container(
                    color: const Color(0xFF1A2230),
                  ),
                ),
              ),
            );
          }
        }

        return GestureDetector(
          onPanUpdate: widget.interactive ? (d) => _panBy(d.delta) : null,
          child: ClipRect(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(color: const Color(0xFF1A2230)),
                ),
                ...tileWidgets,
                // Center Pin Marker
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: widget.isLive
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFE11D48),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.42),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(
                          widget.isLive
                              ? CupertinoIcons.location_fill
                              : CupertinoIcons.placemark_fill,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                      Container(
                        width: 4,
                        height: 8,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
                // Integrated Map Controls
                if (widget.showControls)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Column(
                      children: [
                        _mapBtn(
                          icon: _satellite
                              ? CupertinoIcons.map_fill
                              : CupertinoIcons.globe,
                          tooltip: _satellite ? 'Street Map' : 'Satellite',
                          onTap: () => setState(() => _satellite = !_satellite),
                        ),
                        const SizedBox(height: 6),
                        _mapBtn(
                          icon: CupertinoIcons.plus,
                          tooltip: 'Zoom In',
                          onTap: () => _setZoom(_zoom + 1),
                        ),
                        const SizedBox(height: 6),
                        _mapBtn(
                          icon: CupertinoIcons.minus,
                          tooltip: 'Zoom Out',
                          onTap: () => _setZoom(_zoom - 1),
                        ),
                        if (widget.interactive) ...[
                          const SizedBox(height: 6),
                          _mapBtn(
                            icon: CupertinoIcons.location_fill,
                            tooltip: 'Reset to GPS',
                            onTap: () {
                              setState(() {
                                _lat = widget.initialLat.clamp(-85.0, 85.0);
                                _lng = widget.initialLng.clamp(-180.0, 180.0);
                                _zoom = 16;
                              });
                              widget.onCenterChanged?.call(_lat, _lng);
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _mapBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0xFF141821).withValues(alpha: 0.86),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Icon(icon, size: 16, color: Colors.white),
      ),
    );
  }
}

/// Embedded Location Map card rendered directly inside chat bubbles.
/// Tapping opens [CloudexFullscreenMapScreen] inside CloudeX (no forced external app).
class ChatLocationBubbleCard extends StatelessWidget {
  final ParsedChatLocation location;
  final bool isMe;

  const ChatLocationBubbleCard({
    super.key,
    required this.location,
    required this.isMe,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isMe
        ? Colors.white
        : (isDark ? Colors.white : const Color(0xFF111318));
    final subColor = isMe
        ? Colors.white.withValues(alpha: 0.8)
        : (isDark ? const Color(0xFF9EA4B0) : const Color(0xFF525866));

    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).push(
          CupertinoPageRoute(
            builder: (_) => CloudexFullscreenMapScreen(location: location),
          ),
        );
      },
      child: Container(
        width: 248,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isMe
                ? Colors.white.withValues(alpha: 0.18)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : Colors.black.withValues(alpha: 0.08)),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 136,
              width: double.infinity,
              child: Stack(
                children: [
                  CloudexInteractiveMap(
                    initialLat: location.lat,
                    initialLng: location.lng,
                    initialZoom: 15,
                    interactive: false,
                    isLive: location.isLive,
                    showControls: false,
                  ),
                  if (location.isLive)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF16A34A),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          location.durationText != null
                              ? 'LIVE · ${location.durationText}'
                              : 'LIVE LOCATION',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          location.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: titleColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${location.lat.toStringAsFixed(5)}, ${location.lng.toStringAsFixed(5)}',
                          style: TextStyle(
                            color: subColor,
                            fontSize: 11,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    CupertinoIcons.arrow_up_right_square_fill,
                    size: 18,
                    color: isMe ? Colors.white : const Color(0xFF3B82F6),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen CloudeX Integrated Map viewer for shared & live chat locations.
class CloudexFullscreenMapScreen extends StatelessWidget {
  final ParsedChatLocation location;

  const CloudexFullscreenMapScreen({
    super.key,
    required this.location,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final coords =
        '${location.lat.toStringAsFixed(6)}, ${location.lng.toStringAsFixed(6)}';

    return Scaffold(
      backgroundColor: palette.primarySurface,
      appBar: AppBar(
        backgroundColor: palette.primarySurface,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              location.isLive ? 'CloudeX Live Map' : 'CloudeX Map',
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              location.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.mutedText, fontSize: 11.5),
            ),
          ],
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: CloudexInteractiveMap(
              initialLat: location.lat,
              initialLng: location.lng,
              initialZoom: 16,
              interactive: true,
              isLive: location.isLive,
              showControls: true,
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.primarySurface.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: palette.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: (location.isLive
                                ? const Color(0xFF16A34A)
                                : palette.primaryAccent)
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        location.isLive
                            ? CupertinoIcons.location_fill
                            : CupertinoIcons.placemark_fill,
                        color: location.isLive
                            ? const Color(0xFF16A34A)
                            : palette.primaryAccent,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            location.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            coords,
                            style: TextStyle(
                              color: palette.mutedText,
                              fontSize: 12,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy coordinates',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: coords));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Coordinates copied.')),
                        );
                      },
                      icon: Icon(CupertinoIcons.doc_on_doc,
                          size: 18, color: palette.primaryText),
                    ),
                    IconButton(
                      tooltip: 'Open external directions',
                      onPressed: () {
                        _openUrlExternally(
                          'https://maps.google.com/?q=${location.lat},${location.lng}',
                        );
                      },
                      icon: Icon(CupertinoIcons.compass_fill,
                          size: 20, color: palette.primaryAccent),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
