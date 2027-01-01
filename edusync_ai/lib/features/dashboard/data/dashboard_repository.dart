import '../../../core/network/api_client.dart';
import '../models/dashboard_data.dart';

typedef DashboardFetcher = Future<Map<String, dynamic>> Function();

class DashboardRepository {
  DashboardRepository({required this._fetch});

  factory DashboardRepository.fromApi(ApiClient api) =>
      DashboardRepository(fetch: () => api.getJson('dashboard'));

  final DashboardFetcher _fetch;

  Future<DashboardData> load() async => DashboardData.fromJson(await _fetch());
}
