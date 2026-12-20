part of 'profile_cubit.dart';

enum ProfileStatus { initial, loading, loaded, failure }

final class ProfileState extends Equatable {
  const ProfileState({
    this.status = ProfileStatus.initial,
    this.profile,
    this.errorMessage,
  });

  final ProfileStatus status;
  final UserProfile? profile;
  final String? errorMessage;

  @override
  List<Object?> get props => [status, profile, errorMessage];
}
