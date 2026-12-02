import 'package:material_ui/material_ui.dart';

@immutable
class ThemeState {
  const new({required this.mode});

  final ThemeMode mode;

  ThemeState copyWith({ThemeMode? mode}) {
    return ThemeState(mode: mode ?? this.mode);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ThemeState && other.mode == mode;
  }

  @override
  int get hashCode => mode.hashCode;
}
