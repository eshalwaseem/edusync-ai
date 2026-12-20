import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';


class ThemeCubit extends Cubit<ThemeMode> {
  ThemeCubit({ThemeMode initial = ThemeMode.system}) : super(initial);

  void setMode(ThemeMode mode) => emit(mode);
}
