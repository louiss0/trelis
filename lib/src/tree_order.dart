part of 'text_input.dart';

/// A node in a TreeSelect hierarchy. Branches are not selectable by default.
final class TreeNode<T> {
  TreeNode(
    this.value,
    this.label, {
    List<TreeNode<T>> children = const [],
    this.selectable,
    this.disabledReason,
    this.childrenUnavailableReason,
  }) : children = List.unmodifiable(children) {
    _checkChoiceText(label, disabledReason);
    if (childrenUnavailableReason != null) {
      _checkChoiceText(label, childrenUnavailableReason);
      if (children.isNotEmpty) {
        throw ArgumentError('Unavailable children cannot be supplied.');
      }
    }
  }
  final T value;
  final String label;
  final List<TreeNode<T>> children;
  final bool? selectable;
  final String? disabledReason;

  /// Explains why this branch's children are not currently available.
  final String? childrenUnavailableReason;
  bool get canSelect =>
      selectable ?? (children.isEmpty && childrenUnavailableReason == null);
}
