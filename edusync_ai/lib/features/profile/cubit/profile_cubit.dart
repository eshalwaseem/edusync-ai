import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../shared/widgets/state_views.dart';
import '../data/profile_repository.dart';
import '../models/user_profile.dart';

part 'profile_state.dart';

class ProfileCubit extends Cubit<ProfileState> {
  ProfileCubit(this._repository)
      : super(
          _repository.cached == null
              ? const ProfileState()
              : ProfileState(
                  status: ProfileStatus.loaded,
                  profile: _repository.cached,
                ),
        );

  final ProfileRepository _repository;

  Future<void> load({bool refresh = false}) async {
    emit(ProfileState(status: ProfileStatus.loading, profile: state.profile));
    try {
      final profile = await _repository.fetchMe(refresh: refresh);
      emit(ProfileState(status: ProfileStatus.loaded, profile: profile));
    } on Object catch (error) {
      emit(
        ProfileState(
          status: ProfileStatus.failure,
          profile: state.profile,
          errorMessage: errorMessageOf(error),
        ),
      );
    }
  }

  void updated(UserProfile profile) =>
      emit(ProfileState(status: ProfileStatus.loaded, profile: profile));

  void clear() => emit(const ProfileState());
}
