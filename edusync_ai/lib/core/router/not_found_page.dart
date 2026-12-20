import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/widgets.dart';
import 'routes.dart';

class NotFoundPage extends StatelessWidget {
  const NotFoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: ErrorStateView(
        message: 'We could not find that page.',
        retryLabel: 'Go home',
        onRetry: () => context.go(Routes.splash),
      ),
    );
  }
}
