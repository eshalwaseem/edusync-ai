import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/widgets.dart';

class LoginHeaderBackground extends StatelessWidget {
  const LoginHeaderBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return const ClipRRect(
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      child: ColoredBox(
        color: AppColors.navy,
        child: Stack(children: [BrandDecorCircles()]),
      ),
    );
  }
}

class LoginHeader extends StatelessWidget {
  const LoginHeader({super.key, required this.universityCode});

  final String universityCode;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const BrandLogo(size: 48),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'eduSync AI',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'University Workspace',
                    style: TextStyle(
                      color: AppColors.onNavyMuted,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            if (universityCode.isNotEmpty) _UniversityBadge(universityCode),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'Sign in to your university',
          style: TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Enter your university code or institutional email to access '
          'courses, materials, and the AI assistant.',
          style: TextStyle(
            color: AppColors.onNavyMuted,
            fontSize: 14,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

class _UniversityBadge extends StatelessWidget {
  const _UniversityBadge(this.code);

  final String code;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified_user_outlined, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            code,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
