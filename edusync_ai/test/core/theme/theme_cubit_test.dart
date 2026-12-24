import 'package:bloc_test/bloc_test.dart';
import 'package:edusync_ai/core/theme/cubit/theme_cubit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ThemeCubit starts on the system theme', () {
    expect(ThemeCubit().state, ThemeMode.system);
  });

  blocTest<ThemeCubit, ThemeMode>(
    'setMode changes the theme',
    build: ThemeCubit.new,
    act: (cubit) => cubit
      ..setMode(ThemeMode.dark)
      ..setMode(ThemeMode.light),
    expect: () => const [ThemeMode.dark, ThemeMode.light],
  );
}
