import 'package:flutter/foundation.dart';

/// Keeps what was computed until one of the inputs is another one. Lists count
/// as the same with the same entries.
class Memo<T extends Object> {
  List<Object?> _inputs = const [];
  T? _computed;

  T of(List<Object?> inputs, T Function() compute) {
    final computed = _computed;
    if (computed != null && _areSame(inputs, _inputs)) return computed;

    _inputs = inputs;
    return _computed = compute();
  }

  static bool _areSame(List<Object?> inputs, List<Object?> others) {
    if (inputs.length != others.length) return false;
    for (var i = 0; i < inputs.length; i++) {
      if (!_isSame(inputs[i], others[i])) return false;
    }
    return true;
  }

  static bool _isSame(Object? input, Object? other) =>
      input is List && other is List ? listEquals(input, other) : input == other;
}
