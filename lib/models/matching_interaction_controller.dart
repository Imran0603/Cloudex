import 'quiz_learning_model.dart';

/// Pure state & rule controller for `matching` and `drag_to_match` questions.
/// Supports `tap`, `drag`, and `both` interaction modes, pair replacement,
/// pair removal, reset, and deterministic item ordering.
class MatchingInteractionController {
  final String mode; // 'tap' | 'drag' | 'both'
  final bool allowTapToPair;
  final bool allowDragToPair;
  final bool allowPairReplacement;
  final bool allowResetPairs;
  final bool shuffleLeftItems;
  final bool shuffleRightItems;

  const MatchingInteractionController({
    this.mode = 'both',
    this.allowTapToPair = true,
    this.allowDragToPair = true,
    this.allowPairReplacement = true,
    this.allowResetPairs = true,
    this.shuffleLeftItems = false,
    this.shuffleRightItems = true,
  });

  factory MatchingInteractionController.fromQuestion(QuizQuestion q) {
    final m = q.matchingInteractionMode;
    return MatchingInteractionController(
      mode: (m == 'tap' || m == 'drag' || m == 'both') ? m : 'both',
      allowTapToPair: q.allowTapToPair && m != 'drag',
      allowDragToPair: q.allowDragToPair && m != 'tap',
      allowPairReplacement: q.allowPairReplacement,
      allowResetPairs: q.allowResetPairs,
      shuffleLeftItems: q.shuffleLeftItems,
      shuffleRightItems: q.shuffleRightItems,
    );
  }

  bool get tapEnabled =>
      allowTapToPair && (mode == 'tap' || mode == 'both');

  bool get dragEnabled =>
      allowDragToPair && (mode == 'drag' || mode == 'both');

  List<String> resolveLeftItems(Map<String, String> matchingPairs) {
    final items = matchingPairs.keys.toList();
    if (shuffleLeftItems) items.sort();
    return items;
  }

  List<String> resolveRightItems(Map<String, String> matchingPairs) {
    final items = matchingPairs.values.toList();
    if (shuffleRightItems) items.sort();
    return items;
  }

  /// Assigns [rightItem] to [leftItem], respecting [allowPairReplacement]
  /// and ensuring a right-hand item is not simultaneously bound to two left slots.
  Map<String, String> assignPair(
    Map<String, String> currentPairs,
    String leftItem,
    String rightItem,
  ) {
    final next = Map<String, String>.from(currentPairs);
    if (!allowPairReplacement && next.containsKey(leftItem)) {
      return next;
    }
    next.removeWhere((_, v) => v == rightItem);
    next[leftItem] = rightItem;
    return next;
  }

  Map<String, String> removePair(
    Map<String, String> currentPairs,
    String leftItem,
  ) {
    final next = Map<String, String>.from(currentPairs);
    next.remove(leftItem);
    return next;
  }

  Map<String, String> resetPairs() => <String, String>{};
}

