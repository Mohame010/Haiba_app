import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/entities/home_interstitial_ad.dart';

class HomeInterstitialAdService {
  HomeInterstitialAdService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  static const _dismissedBox = 'home_interstitial_ad_dismissals';
  // Bump this when the ad interaction behavior changes so an ad dismissed by
  // an older buggy build can be shown once again after an app update.
  static const _dismissalVersion = 'v2';
  final SupabaseClient _client;

  Future<List<HomeInterstitialAd>> fetchAvailableAds() async {
    final rows = await _client
        .from('home_interstitial_ads')
        .select()
        .eq('is_active', true)
        .order('sort_order', ascending: true)
        .order('created_at', ascending: false);
    final now = DateTime.now();
    final dismissed = await _dismissedToday();
    return rows
        .whereType<Map>()
        .map((row) => HomeInterstitialAd.fromMap(Map<String, dynamic>.from(row)))
        .where((ad) => ad.isAvailableAt(now) && !dismissed.contains(ad.id))
        .toList(growable: false);
  }

  Future<void> dismiss(String adId) async {
    final box = await _openBox();
    final key = _todayKey(adId);
    await box.put(key, true);
  }

  Future<Set<String>> _dismissedToday() async {
    final box = await _openBox();
    final prefix = '$_dismissalVersion::${_dateKey()}::';
    return box.keys
        .whereType<String>()
        .where((key) => key.startsWith(prefix))
        .map((key) => key.substring(prefix.length))
        .toSet();
  }

  String _dateKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  String _todayKey(String adId) => '$_dismissalVersion::${_dateKey()}::$adId';

  Future<Box<dynamic>> _openBox() async {
    if (Hive.isBoxOpen(_dismissedBox)) return Hive.box<dynamic>(_dismissedBox);
    return Hive.openBox<dynamic>(_dismissedBox);
  }
}
