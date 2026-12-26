import '../../../core/network/api_client.dart';
import '../models/user_profile.dart';

typedef ProfileLoader = Future<Map<String, dynamic>> Function(
  String? universityCode,
);

class ProfileRepository {
  ProfileRepository({required this._load});

  factory ProfileRepository.fromApi(ApiClient api) => ProfileRepository(
        load: (universityCode) => api.getJson(
          'me',
          query: {'university_code': ?universityCode},
        ),
      );

  final ProfileLoader _load;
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

  void clear() => _cached = null;
}
