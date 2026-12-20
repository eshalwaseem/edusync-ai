import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';

class LoginFieldLabel extends StatelessWidget {
  const LoginFieldLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          text,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const Spacer(),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Lavender, rounded field style from the login design.
InputDecoration loginFieldDecoration({
  String? hint,
  IconData? prefixIcon,
  Widget? suffix,
  String? errorText,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  return InputDecoration(
    hintText: hint,
    errorText: errorText,
    hintStyle: const TextStyle(color: AppColors.textMuted),
    filled: true,
    fillColor: AppColors.fieldFill,
    prefixIcon:
        prefixIcon == null ? null : Icon(prefixIcon, color: AppColors.primary),
    suffixIcon: suffix,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    border: border(AppColors.fieldBorder),
    enabledBorder: border(AppColors.fieldBorder),
    focusedBorder: border(AppColors.primary, 1.6),
    errorBorder: border(Colors.red.shade400),
    focusedErrorBorder: border(Colors.red.shade400, 1.6),
  );
}
