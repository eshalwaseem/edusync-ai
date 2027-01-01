import 'package:edusync_ai/features/profile/cubit/profile_cubit.dart';
import 'package:edusync_ai/features/profile/data/profile_repository.dart';
import 'package:edusync_ai/features/profile/view/view.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/profiles.dart';

void main() {
  late ProfileRepository repository;
  late ProfileCubit profiles;
  late List<Map<String, dynamic>> sent;

  setUp(() async {
    sent = [];
    repository = ProfileRepository(
      load: (_) async => meJson(),
      save: (changes) async {
        sent.add(changes);
        return meJson(fullName: changes['full_name'] as String);
      },
    );
    profiles = ProfileCubit(repository);
    await profiles.load();
  });

  tearDown(() => profiles.close());

  Future<void> open(WidgetTester tester) => tester.pumpWidget(
        RepositoryProvider.value(
          value: repository,
          child: BlocProvider.value(
            value: profiles,
            child: const MaterialApp(home: ProfilePage()),
          ),
        ),
      );

  testWidgets('email, role and university are shown but cannot be edited',
      (tester) async {
    await open(tester);

    expect(find.text('se231028@dsu.edu.pk'), findsOneWidget);
    expect(find.text('Student'), findsOneWidget);
    expect(find.text('DHA Suffa University (DSU)'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
  });

  testWidgets('a changed name is saved and shown everywhere', (tester) async {
    await open(tester);

    await tester.enterText(
      find.byKey(const Key('profile_fullName')),
      'Hafsa Hanif Khan',
    );
    await tester.ensureVisible(find.byKey(const Key('profile_save')));
    await tester.tap(find.byKey(const Key('profile_save')));
    await tester.pumpAndSettle();

    expect(sent.single['full_name'], 'Hafsa Hanif Khan');
    expect(find.text('Your profile was saved.'), findsOneWidget);
    expect(profiles.state.profile?.fullName, 'Hafsa Hanif Khan');
  });

  testWidgets('the bottom bar and Sign out are on the profile', (tester) async {
    await open(tester);

    expect(find.byKey(const Key('role_bottom_bar')), findsOneWidget);
    expect(find.text('AI Chat'), findsOneWidget);
    expect(find.byKey(const Key('profile_sign_out')), findsOneWidget);
  });
}
