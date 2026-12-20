import '../../../core/network/api_client.dart';
import '../models/user_profile.dart';

typedef ProfileLoader = Future<Map<String, dynamic>> Function();


class ProfileRepository {
  ProfileRepository({required ProfileLoader load}) : _load = load;

  factory ProfileRepository.fromApi(ApiClient api) =>
      ProfileRepository(load: () => api.getJson('me'));

  final ProfileLoader _load;
  UserProfile? _cached;

  UserProfile? get cached => _cached;

  Future<UserProfile> fetchMe({bool refresh = false}) async {
    final cached = _cached;
    if (!refresh && cached != null) return cached;
    final profile = UserProfile.fromJson(await _load());
    _cached = profile;
    return profile;
  }

  void clear() => _cached = null;
}
