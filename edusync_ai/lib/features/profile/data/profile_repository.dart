import '../../../core/network/api_client.dart';
import '../models/user_profile.dart';

typedef ProfileLoader = Future<Map<String, dynamic>> Function(
  String? universityCode,
);

typedef ProfileSaver = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> changes,
);

class ProfileRepository {
    ProfileRepository({required this._load, this._save});

  factory ProfileRepository.fromApi(ApiClient api) => ProfileRepository(
        load: (universityCode) => api.getJson(
          'me',
          query: {'university_code': ?universityCode},
        ),
        save: (changes) => api.patchJson('me', body: changes),
      );

  final ProfileLoader _load;
  final ProfileSaver? _save;
  UserProfile? _cached;

  UserProfile? get cached => _cached;


  Future<UserProfile> fetchMe({
    bool refresh = false,
    String? universityCode,
  }) async {
    final cached = _cached;
    if (!refresh && universityCode == null && cached != null) return cached;
    final profile = UserProfile.fromJson(await _load(universityCode));
    _cached = profile;
    return profile;
  }

  /// AUTH-15 (FR-013): saves the display name and phone; an empty phone
  /// removes it. Role, email and university cannot be changed.
  Future<UserProfile> update({
    required String fullName,
    required String phone,
  }) async {
    final save = _save;
    if (save == null) throw StateError('Saving the profile is not set up.');
    final profile = UserProfile.fromJson(
      await save({'full_name': fullName.trim(), 'phone': phone.trim()}),
    );
    _cached = profile;
    return profile;
  }

  void clear() => _cached = null;
}
