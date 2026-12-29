import 'dart:async';
import 'package:flutter/material.dart';

/// Smooth auto-scrolling horizontal marquee for long video/song titles.
/// - Renders razor-sharp static text with ZERO edge fade when it fits.
/// - When overflowing, applies a silky gradient fade ONLY on the overflowing
///   edge(s) so characters never clip sharply at the boundary.
class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final double velocity; // logical pixels per second

  const MarqueeText(
    this.text, {
    super.key,
    required this.style,
    this.velocity = 34.0,
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> {
  final ScrollController _scroll = ScrollController();
  Timer? _loopTimer;
  bool _running = false;
  bool _hasOverflow = false;
  bool _fadeLeft = false;
  bool _fadeRight = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateEdgeFades);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateEdgeFades();
      _startLoop();
    });
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _updateEdgeFades();
        _startLoop();
      });
    }
  }

  void _updateEdgeFades() {
    if (!mounted || !_scroll.hasClients) return;
    final maxExt = _scroll.position.maxScrollExtent;
    final off = _scroll.offset;
    final overflow = maxExt > 2.0;
    final left = overflow && off > 2.0;
    final right = overflow && off < (maxExt - 2.0);
    if (overflow != _hasOverflow || left != _fadeLeft || right != _fadeRight) {
      setState(() {
        _hasOverflow = overflow;
        _fadeLeft = left;
        _fadeRight = right;
      });
    }
  }

  Future<void> _startLoop() async {
    if (_running || !mounted) return;
    _running = true;
    try {
      while (mounted) {
        await Future.delayed(const Duration(milliseconds: 1600));
        if (!mounted || !_scroll.hasClients) break;
        _updateEdgeFades();
        final maxExt = _scroll.position.maxScrollExtent;
        if (maxExt <= 2.0) {
          await Future.delayed(const Duration(seconds: 2));
          continue;
        }
        final ms = ((maxExt / widget.velocity) * 1000).round().clamp(1400, 18000);
        await _scroll.animateTo(
          maxExt,
          duration: Duration(milliseconds: ms),
          curve: Curves.linear,
        );
        if (!mounted || !_scroll.hasClients) break;
        await Future.delayed(const Duration(milliseconds: 1400));
        if (!mounted || !_scroll.hasClients) break;
        await _scroll.animateTo(
          0,
          duration: Duration(milliseconds: ms),
          curve: Curves.linear,
        );
      }
    } catch (_) {
    } finally {
      _running = false;
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_updateEdgeFades);
    _loopTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text(
        widget.text,
        maxLines: 1,
        softWrap: false,
        style: widget.style,
      ),
    );

    if (!_hasOverflow || (!_fadeLeft && !_fadeRight)) {
      return child;
    }

    return ShaderMask(
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          _fadeLeft ? Colors.transparent : Colors.white,
          _fadeLeft ? Colors.transparent : Colors.white,
          Colors.white,
          Colors.white,
          _fadeRight ? Colors.transparent : Colors.white,
          _fadeRight ? Colors.transparent : Colors.white,
        ],
        stops: const [0.0, 0.025, 0.11, 0.86, 0.965, 1.0],
      ).createShader(rect),
      blendMode: BlendMode.dstIn,
      child: Padding(
        padding: EdgeInsets.only(
          left: _fadeLeft ? 3.0 : 0.0,
          right: _fadeRight ? 3.0 : 0.0,
        ),
        child: ClipRect(child: child),
      ),
    );
  }
}
