import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/cubit/theme_cubit.dart';

class ThemeMenuButton extends StatelessWidget {
  const ThemeMenuButton({super.key});

  static const _labels = {
    ThemeMode.system: 'System theme',
    ThemeMode.light: 'Light theme',
    ThemeMode.dark: 'Dark theme',
  };

  @override
  Widget build(BuildContext context) {
    final current = context.watch<ThemeCubit>().state;
    return PopupMenuButton<ThemeMode>(
      tooltip: 'Theme',
      icon: const Icon(Icons.brightness_6_outlined),
      initialValue: current,
      onSelected: context.read<ThemeCubit>().setMode,
      itemBuilder: (context) => [
        for (final entry in _labels.entries)
          CheckedPopupMenuItem(
            value: entry.key,
            checked: entry.key == current,
            child: Text(entry.value),
          ),
      ],
    );
  }
}
