import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';

class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(Icons.school_outlined, color: Colors.white, size: size * 0.5),
    );
  }
}

class BrandDecorCircles extends StatelessWidget {
  const BrandDecorCircles({super.key});

  @override
  Widget build(BuildContext context) {
    return const Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(top: -70, right: -100, child: _Circle(280, AppColors.decorIndigo)),
            Positioned(top: -30, right: 120, child: _Circle(70, AppColors.decorAmber)),
            Positioned(top: 110, right: -40, child: _Circle(130, AppColors.decorTeal)),
          ],
        ),
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle(this.size, this.color);

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
