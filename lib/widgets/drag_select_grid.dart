import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Reusable drag-to-select ("leret jari atas fail") controller for any
/// multi-select grid or list (Gallery, Folders, Albums, Private Vault, Docs).
///
/// Register each selectable item's [GlobalKey] with [registerKey], wrap the
/// scrollable area in [DragSelectArea], and whenever selection mode is active,
/// sliding a finger across items automatically ticks/unticks them smoothly.
class DragSelectController {
  final Map<String, GlobalKey> _keys = {};
  final Set<String> _touchedInDrag = {};
  bool _dragSelectTargetState = true;
  bool _isDragging = false;

  GlobalKey keyFor(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  void pruneTo(Set<String> activeIds) {
    _keys.removeWhere((k, _) => !activeIds.contains(k));
  }

  String? _hitTestId(Offset globalPos) {
    for (final entry in _keys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is RenderBox && ro.hasSize && ro.attached) {
        final topLeft = ro.localToGlobal(Offset.zero);
        final rect = topLeft & ro.size;
        if (rect.contains(globalPos)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  void startDrag(
    Offset globalPos, {
    required bool Function(String id) isSelected,
    required void Function(String id, bool select) onSetSelected,
  }) {
    _touchedInDrag.clear();
    _isDragging = true;
    final hit = _hitTestId(globalPos);
    if (hit != null) {
      _dragSelectTargetState = !isSelected(hit);
      _touchedInDrag.add(hit);
      HapticFeedback.selectionClick();
      onSetSelected(hit, _dragSelectTargetState);
    } else {
      _dragSelectTargetState = true;
    }
  }

  void updateDrag(
    Offset globalPos, {
    required void Function(String id, bool select) onSetSelected,
  }) {
    if (!_isDragging) return;
    final hit = _hitTestId(globalPos);
    if (hit != null && _touchedInDrag.add(hit)) {
      HapticFeedback.selectionClick();
      onSetSelected(hit, _dragSelectTargetState);
    }
  }

  void endDrag() {
    _isDragging = false;
    _touchedInDrag.clear();
  }
}

/// Wraps a grid/list so horizontal or long-press drag gestures smoothly tick
/// multiple files when [enabled] (selection mode) is true.
class DragSelectArea extends StatelessWidget {
  final bool enabled;
  final DragSelectController controller;
  final bool Function(String id) isSelected;
  final void Function(String id, bool select) onSetSelected;
  final Widget child;

  const DragSelectArea({
    super.key,
    required this.enabled,
    required this.controller,
    required this.isSelected,
    required this.onSetSelected,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (d) => controller.startDrag(
        d.globalPosition,
        isSelected: isSelected,
        onSetSelected: onSetSelected,
      ),
      onHorizontalDragUpdate: (d) => controller.updateDrag(
        d.globalPosition,
        onSetSelected: onSetSelected,
      ),
      onHorizontalDragEnd: (_) => controller.endDrag(),
      onHorizontalDragCancel: () => controller.endDrag(),
      onLongPressMoveUpdate: (d) => controller.updateDrag(
        d.globalPosition,
        onSetSelected: onSetSelected,
      ),
      onLongPressEnd: (_) => controller.endDrag(),
      child: child,
    );
  }
}
