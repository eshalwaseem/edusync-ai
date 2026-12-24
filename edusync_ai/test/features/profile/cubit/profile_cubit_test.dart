import 'package:bloc_test/bloc_test.dart';
import 'package:edusync_ai/core/network/api_error.dart';
import 'package:edusync_ai/features/profile/cubit/profile_cubit.dart';
import 'package:edusync_ai/features/profile/models/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/profiles.dart';

void main() {
  group('ProfileCubit', () {
    final profile = UserProfile.fromJson(meJson());

    blocTest<ProfileCubit, ProfileState>(
      'load: loading, then loaded',
      build: () => ProfileCubit(fakeProfiles()),
      act: (cubit) => cubit.load(),
      expect: () => [
        const ProfileState(status: ProfileStatus.loading),
        ProfileState(status: ProfileStatus.loaded, profile: profile),
      ],
      verify: (cubit) => expect(cubit.state.profile?.firstName, 'Eshaal'),
    );

    blocTest<ProfileCubit, ProfileState>(
      'load failure shows the API message',
      build: () => ProfileCubit(
        fakeProfiles(
          error: const ApiError(
            code: 'server_error',
            message: 'Server unavailable.',
            statusCode: 503,
          ),
        ),
      ),
      act: (cubit) => cubit.load(),
      expect: () => const [
        ProfileState(status: ProfileStatus.loading),
        ProfileState(
          status: ProfileStatus.failure,
          errorMessage: 'Server unavailable.',
        ),
      ],
    );

    blocTest<ProfileCubit, ProfileState>(
      'clear removes the profile (FR-010)',
      build: () => ProfileCubit(fakeProfiles()),
      act: (cubit) async {
        await cubit.load();
        cubit.clear();
      },
      skip: 2,
      expect: () => const [ProfileState()],
    );
  });
}
