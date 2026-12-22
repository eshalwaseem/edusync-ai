class PageResult<T> {
  const PageResult({
    required this.items,
    required this.page,
    required this.pageSize,
    required this.total,
  });

  factory PageResult.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic> item) itemFromJson,
  ) {
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException('List response has no items.');
    }
    return PageResult(
      items: [
        for (final item in rawItems) itemFromJson(item as Map<String, dynamic>),
      ],
      page: (json['page'] as num?)?.toInt() ?? 1,
      pageSize: (json['page_size'] as num?)?.toInt() ?? defaultPageSize,
      total: (json['total'] as num?)?.toInt() ?? rawItems.length,
    );
  }

  static const defaultPageSize = 20;
  static const maxPageSize = 100;

  final List<T> items;
  final int page;
  final int pageSize;
  final int total;

  bool get isEmpty => total == 0;

  bool get hasNextPage => page * pageSize < total;

  static Map<String, dynamic> query({
    int page = 1,
    int pageSize = defaultPageSize,
  }) =>
      {
        'page': page < 1 ? 1 : page,
        'page_size': pageSize.clamp(1, maxPageSize),
      };
}
