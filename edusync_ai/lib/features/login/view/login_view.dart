import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/widgets.dart';
import '../cubit/login_cubit.dart';
import '../widgets/widgets.dart';

class LoginView extends StatelessWidget {
  const LoginView({super.key});

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;

    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.translucent,
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: FitToHeight(
            height: screenHeight,
            child: _LoginContent(showInfoCard: screenHeight >= 700),
          ),
        ),
      ),
    );
  }
}

class _LoginContent extends StatelessWidget {
  const _LoginContent({required this.showInfoCard});

  final bool showInfoCard;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 270,
          child: LoginHeaderBackground(),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BlocSelector<LoginCubit, LoginState, String>(
                  selector: (state) => state.normalizedCode,
                  builder: (context, code) => LoginHeader(universityCode: code),
                ),
                const SizedBox(height: 18),
                const LoginFormCard(child: LoginForm()),
                if (showInfoCard) ...[
                  const SizedBox(height: 16),
                  const LoginInfoCard(),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Protected by tenant-isolated authentication',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
