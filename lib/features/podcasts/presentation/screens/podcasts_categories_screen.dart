import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../../../core/theme/app_colors.dart';
import '../../data/repositories/podcasts_repository.dart';
import '../../domain/entities/podcast_entity.dart';
import 'podcast_category_episodes_screen.dart';
import 'podcast_player_screen.dart';
import '../widgets/audiobook_vinyl_stage.dart';
import '../widgets/podcast_episode_intro_sheet.dart';

class _PodcastCategoryGroup {
  const _PodcastCategoryGroup({required this.name, required this.episodes});

  final String name;
  final List<PodcastEpisode> episodes;

  PodcastEpisode get latestEpisode => episodes.first;
}

class PodcastsCategoriesScreen extends StatefulWidget {
  const PodcastsCategoriesScreen({super.key});

  @override
  State<PodcastsCategoriesScreen> createState() =>
      _PodcastsCategoriesScreenState();
}

class _PodcastsCategoriesScreenState extends State<PodcastsCategoriesScreen> {
  final PodcastsRepository _repository = PodcastsRepository();
  final TextEditingController _searchController = TextEditingController();

  List<_PodcastCategoryGroup> _categories = const [];
  bool _isLoading = true;
  String? _errorMessage;
  String _searchQuery = '';
  bool? _audiobookFilter;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final episodes = await _repository.fetchEpisodes(latestFirst: true);
      final grouped = <String, List<PodcastEpisode>>{};
      for (final ep in episodes) {
        final category = ep.isAudiobook
            ? 'audiobook:${ep.id}'
            : ep.category.trim().isEmpty
            ? 'تعليمي'
            : ep.category.trim();
        grouped.putIfAbsent(category, () => []).add(ep);
      }

      final categories =
          grouped.entries
              .map(
                (entry) => _PodcastCategoryGroup(
                  name: entry.key.startsWith('audiobook:')
                      ? entry.value.first.title
                      : entry.key,
                  episodes: entry.value,
                ),
              )
              .toList()
            ..sort((a, b) {
              final aTime =
                  a.latestEpisode.publishedAt ??
                  DateTime.fromMillisecondsSinceEpoch(0);
              final bTime =
                  b.latestEpisode.publishedAt ??
                  DateTime.fromMillisecondsSinceEpoch(0);
              return bTime.compareTo(aTime);
            });

      if (!mounted) return;
      setState(() {
        _categories = categories;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'تعذر تحميل فئات البودكاست الآن. حاول مرة أخرى.';
        _isLoading = false;
      });
    }
  }

  List<_PodcastCategoryGroup> get _filteredCategories {
    final query = _searchQuery.trim().toLowerCase();
    return _categories.where((group) {
      final isAudiobook = group.latestEpisode.isAudiobook;
      final matchesType =
          _audiobookFilter == null || isAudiobook == _audiobookFilter;
      final matchesSearch =
          query.isEmpty ||
          group.name.toLowerCase().contains(query) ||
          group.latestEpisode.title.toLowerCase().contains(query);
      return matchesType && matchesSearch;
    }).toList();
  }

  Future<void> _openCategory(_PodcastCategoryGroup group) async {
    if (group.latestEpisode.isAudiobook && group.episodes.length == 1) {
      final play = await PodcastEpisodeIntroSheet.show(
        context,
        group.latestEpisode,
      );
      if (!mounted || play != true) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PodcastPlayerScreen(episode: group.latestEpisode),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PodcastCategoryEpisodesScreen(
          category: group.name,
          initialEpisodes: group.episodes,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredCategories;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: true,
          title: Text(
            'قسم البودكاست والكتب الصوتية',
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              fontFamily: 'IBM',
            ),
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 2.h, 20.w, 10.h),
              child: Row(
                children: [
                  _buildTypeFilter('الكل', null, Icons.library_music_rounded),
                  SizedBox(width: 8.w),
                  _buildTypeFilter('بودكاست', false, Icons.podcasts_rounded),
                  SizedBox(width: 8.w),
                  _buildTypeFilter('كتب صوتية', true, Icons.album_rounded),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 6.h, 20.w, 12.h),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _searchQuery = value),
                style: TextStyle(
                  fontSize: 13.5.sp,
                  color: AppColors.textPrimary,
                  fontFamily: 'IBM',
                ),
                decoration: InputDecoration(
                  hintText: 'ابحث عن فئة بودكاست...',
                  hintStyle: TextStyle(
                    fontSize: 13.sp,
                    color: AppColors.textMuted,
                    fontFamily: 'IBM',
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: AppColors.textSecondary,
                    size: 20.sp,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                          icon: Icon(
                            Icons.close_rounded,
                            color: AppColors.textSecondary,
                            size: 18.sp,
                          ),
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 14.w,
                    vertical: 12.h,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14.r),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14.r),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14.r),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadCategories,
                color: AppColors.primary,
                child: _buildBody(filtered),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypeFilter(String label, bool? value, IconData icon) {
    final selected = _audiobookFilter == value;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(24.r),
        onTap: () => setState(() => _audiobookFilter = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 5.w),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Colors.white,
            borderRadius: BorderRadius.circular(24.r),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15.sp,
                color: selected ? Colors.white : AppColors.textSecondary,
              ),
              SizedBox(width: 4.w),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.textSecondary,
                    fontFamily: 'IBM',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(List<_PodcastCategoryGroup> filtered) {
    if (_isLoading) {
      return _buildShimmer();
    }

    if (_errorMessage != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 60.h),
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 48.sp,
            color: AppColors.error,
          ),
          SizedBox(height: 12.h),
          Text(
            _errorMessage!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.sp,
              color: AppColors.textSecondary,
              fontFamily: 'IBM',
            ),
          ),
          SizedBox(height: 16.h),
          Center(
            child: ElevatedButton(
              onPressed: _loadCategories,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
              child: const Text('إعادة المحاولة'),
            ),
          ),
        ],
      );
    }

    if (filtered.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 60.h),
        children: [
          Container(
            width: 68.w,
            height: 68.w,
            decoration: BoxDecoration(
              color: AppColors.primary.withAlpha(20),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.podcasts_rounded,
              size: 34.sp,
              color: AppColors.primary,
            ),
          ),
          SizedBox(height: 14.h),
          Text(
            _searchQuery.trim().isNotEmpty
                ? 'لا توجد فئات مطابقة لبحثك'
                : 'لا توجد فئات بودكاست متاحة حاليًا',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              fontFamily: 'IBM',
            ),
          ),
        ],
      );
    }

    return GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 14.w,
        mainAxisSpacing: 14.h,
        childAspectRatio: 0.80,
      ),
      itemCount: filtered.length,
      itemBuilder: (context, index) => _buildCategoryCard(filtered[index]),
    );
  }

  Widget _buildCategoryCard(_PodcastCategoryGroup group) {
    final latest = group.latestEpisode;
    final hasCover = latest.coverUrl != null && latest.coverUrl!.isNotEmpty;
    final countLabel = group.episodes.length == 1
        ? 'حلقة واحدة'
        : '${group.episodes.length} حلقات';

    return GestureDetector(
      onTap: () => _openCategory(group),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18.r),
          border: Border.all(color: AppColors.border.withAlpha(110)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(8),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 11,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (latest.isAudiobook)
                    AudiobookVinylArtwork(coverUrl: latest.coverUrl)
                  else if (hasCover)
                    Image.network(
                      latest.coverUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _fallbackCover(),
                    )
                  else
                    _fallbackCover(),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withAlpha(20),
                            Colors.black.withAlpha(155),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 10.h,
                    right: 10.w,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8.w,
                        vertical: 4.h,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withAlpha(225),
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: Text(
                        countLabel,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10.sp,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'IBM',
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 40.w,
                      height: 40.w,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(225),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        group.latestEpisode.isAudiobook
                            ? Icons.menu_book_rounded
                            : Icons.podcasts_rounded,
                        color: AppColors.primary,
                        size: 22.sp,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 8,
              child: Padding(
                padding: EdgeInsets.all(10.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      group.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                        fontFamily: 'IBM',
                        height: 1.25,
                      ),
                    ),
                    if (latest.levelLabel.isNotEmpty)
                      Text(
                        latest.levelLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.sp,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                          fontFamily: 'IBM',
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            latest.isAudiobook ? latest.host : latest.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5.sp,
                              color: AppColors.textSecondary,
                              fontFamily: 'IBM',
                            ),
                          ),
                        ),
                        SizedBox(width: 4.w),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 11.sp,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackCover() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
        ),
      ),
    );
  }

  Widget _buildShimmer() {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade200,
      highlightColor: Colors.grey.shade100,
      child: GridView.builder(
        padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 14.w,
          mainAxisSpacing: 14.h,
          childAspectRatio: 0.80,
        ),
        itemCount: 4,
        itemBuilder: (_, _) => Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18.r),
          ),
        ),
      ),
    );
  }
}
