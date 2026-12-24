import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/shared/widgets/state_views.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('loading shows a spinner and an optional label', (tester) async {
    await tester.pumpWidget(host(const LoadingStateView(label: 'Loading courses')));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading courses'), findsOneWidget);
  });

  testWidgets('empty shows a title and a message', (tester) async {
    await tester.pumpWidget(
      host(
        const EmptyStateView(
          title: 'No courses yet',
          message: 'Your enrolled courses will appear here.',
        ),
      ),
    );

    expect(find.text('No courses yet'), findsOneWidget);
    expect(find.text('Your enrolled courses will appear here.'), findsOneWidget);
  });

  testWidgets('error shows the message and retries when tapped', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      host(
        ErrorStateView(
          message: "Can't reach the server.",
          onRetry: () => retries++,
        ),
      ),
    );

    expect(find.text("Can't reach the server."), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Try again'));
    expect(retries, 1);
  });

  testWidgets('error without a retry action shows no button', (tester) async {
    await tester.pumpWidget(host(const ErrorStateView(message: 'Failed.')));

    expect(find.byType(OutlinedButton), findsNothing);
  });

  test('errorMessageOf uses the API message or a safe default', () {
    const apiError = ApiError(code: 'timeout', message: 'The server took too long.');

    expect(errorMessageOf(apiError), 'The server took too long.');
    expect(errorMessageOf(Exception('secret detail')), 'Something went wrong. Please try again.');
  });
}
