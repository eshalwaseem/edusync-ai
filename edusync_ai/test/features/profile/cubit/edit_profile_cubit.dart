import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/features/profile/cubit/edit_profile_cubit.dart';
import 'package:edusync_ai/features/profile/data/profile_repository.dart';
import 'package:edusync_ai/features/profile/models/user_profile.dart';
import 'package:edusync_ai/shared/models/form_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/profiles.dart';

void main() {
  late List<Map<String, dynamic>> sent;
  late Object? failure;
  late ProfileRepository repository;
  final profile = UserProfile.fromJson(meJson());

  setUp(() {
    sent = [];
    failure = null;
    repository = ProfileRepository(
      load: (_) async => meJson(),
      save: (changes) async {
        sent.add(changes);
        final error = failure;
        if (error != null) throw error;
        return {
          ...meJson(fullName: changes['full_name'] as String),
          'phone': (changes['phone'] as String).isEmpty ? null : changes['phone'],
        };
      },
    );
  });

  EditProfileCubit build() => EditProfileCubit(repository, profile: profile);

  test('starts with the current name and phone', () {
    final cubit = build();
    expect(cubit.state.fullName, 'Hafsa Hanif');
    expect(cubit.state.phone, '');
  });

  test('saves only the name and phone, trimmed', () async {
    final cubit = build()
      ..fullNameChanged('  Hafsa H.  ')
      ..phoneChanged(' +92 300 1234567 ');

    final saved = await cubit.save();

    expect(sent.single, {'full_name': 'Hafsa H.', 'phone': '+92 300 1234567'});
    expect(saved?.fullName, 'Hafsa H.');
    expect(saved?.phone, '+92 300 1234567');
    expect(cubit.state.status, FormStatus.success);
    expect(cubit.state.message, 'Your profile was saved.');
    expect(repository.cached?.fullName, 'Hafsa H.'); // shown everywhere
  });

  test('an empty phone removes it', () async {
    final cubit = build()..phoneChanged('   ');
    final saved = await cubit.save();
    expect(sent.single['phone'], '');
    expect(saved?.phone, isNull);
  });

  test('an empty name or a bad phone is not sent', () async {
    final cubit = build()
      ..fullNameChanged('  ')
      ..phoneChanged('12ab');
    expect(await cubit.save(), isNull);
    expect(cubit.state.fullNameError, 'Enter your name.');
    expect(cubit.state.phoneError, contains('7 to 15 digits'));
    expect(sent, isEmpty);
  });

  test('phone rules', () {
    expect(EditProfileCubit.phoneError(''), isNull);
    expect(EditProfileCubit.phoneError('03001234567'), isNull);
    expect(EditProfileCubit.phoneError('+92 (300) 123-4567'), isNull);
    expect(EditProfileCubit.phoneError('12345'), isNotNull); // too short
    expect(EditProfileCubit.phoneError('+92 300 1234567890123'), isNotNull);
  });

  test('a refusal from the server is shown', () async {
    failure = const ApiError(
      code: 'validation_failed',
      message: 'Check the highlighted fields.',
      statusCode: 422,
    );
    final cubit = build()..fullNameChanged('New Name');
    expect(await cubit.save(), isNull);
    expect(cubit.state.status, FormStatus.failure);
    expect(cubit.state.message, 'Check the highlighted fields.');
  });
}
