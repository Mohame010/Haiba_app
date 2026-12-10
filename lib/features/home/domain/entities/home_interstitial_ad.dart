class HomeInterstitialAd {
  const HomeInterstitialAd({
    required this.id,
    required this.title,
    required this.imageUrl,
    required this.sortOrder,
    required this.displayDays,
    required this.startsAt,
    required this.endsAt,
    this.actionRoute,
    this.actionExtra,
    this.isActive = true,
  });

  final String id;
  final String title;
  final String imageUrl;
  final String? actionRoute;
  final String? actionExtra;
  final int sortOrder;
  /// ISO weekday numbers: Monday = 1 ... Sunday = 7.
  final List<int> displayDays;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool isActive;

  bool isAvailableAt(DateTime now) {
    if (!isActive || imageUrl.trim().isEmpty) return false;
    if (startsAt != null && now.isBefore(startsAt!)) return false;
    if (endsAt != null && now.isAfter(endsAt!)) return false;
    return displayDays.isEmpty || displayDays.contains(now.weekday);
  }

  factory HomeInterstitialAd.fromMap(Map<String, dynamic> map) {
    final rawDays = map['display_days'];
    final days = rawDays is List
        ? rawDays
              .map((value) => value is num ? value.toInt() : int.tryParse('$value'))
              .whereType<int>()
              .where((day) => day >= 1 && day <= 7)
              .toSet()
              .toList()
        : const <int>[];
    final rawImageUrl = map['image_url']?.toString().trim() ?? '';
    final rawRoute = map['action_route']?.toString().trim();
    return HomeInterstitialAd(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      imageUrl: rawImageUrl.replaceFirst(r'\://', '://'),
      actionRoute: rawRoute == null || rawRoute.isEmpty
          ? null
          : rawRoute.startsWith('/')
          ? rawRoute
          : '/$rawRoute',
      actionExtra: map['action_extra']?.toString(),
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      displayDays: days,
      startsAt: DateTime.tryParse(map['starts_at']?.toString() ?? ''),
      endsAt: DateTime.tryParse(map['ends_at']?.toString() ?? ''),
      isActive: map['is_active'] != false,
    );
  }
}
