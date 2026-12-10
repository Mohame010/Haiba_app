import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../../../core/theme/app_colors.dart';
import '../../data/repositories/podcasts_repository.dart';
import '../../domain/entities/podcast_entity.dart';
import 'podcast_player_screen.dart';
import '../widgets/podcast_episode_intro_sheet.dart';

const _audiobooksCategoryName = 'الكتب الصوتية';

class PodcastCategoryEpisodesScreen extends StatefulWidget {
  const PodcastCategoryEpisodesScreen({
    super.key,
    required this.category,
    this.initialEpisodes,
  });

  final String category;
  final List<PodcastEpisode>? initialEpisodes;

  @override
  State<PodcastCategoryEpisodesScreen> createState() =>
      _PodcastCategoryEpisodesScreenState();
}

class _PodcastCategoryEpisodesScreenState
    extends State<PodcastCategoryEpisodesScreen> {
  final PodcastsRepository _repository = PodcastsRepository();

  List<PodcastEpisode> _episodes = const [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialEpisodes;
    if (initial != null && initial.isNotEmpty) {
      _episodes = initial;
      _isLoading = false;
    } else {
      _loadEpisodes();
    }
  }

  Future<void> _loadEpisodes() async {
    if (_episodes.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final allEpisodes = await _repository.fetchEpisodes(
        category: widget.category == _audiobooksCategoryName
            ? null
            : widget.category,
        latestFirst: true,
      );
      final episodes = allEpisodes
          .where((episode) => widget.category == _audiobooksCategoryName
              ? episode.isAudiobook
              : !episode.isAudiobook)
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _episodes = episodes;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        if (_episodes.isEmpty) {
          _errorMessage = 'تعذر تحميل حلقات هذه الفئة الآن. حاول مرة أخرى.';
        }
      });
    }
  }

  Future<void> _openEpisode(PodcastEpisode episode) async {
    final play = await PodcastEpisodeIntroSheet.show(context, episode);
    if (!mounted || play != true) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PodcastPlayerScreen(episode: episode)),
    );
  }

  @override
  Widget build(BuildContext context) {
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
            widget.category,
            style: TextStyle(
              fontSize: 17.sp,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              fontFamily: 'IBM',
            ),
          ),
        ),
        body: RefreshIndicator(
          onRefresh: _loadEpisodes,
          color: AppColors.primary,
          child: _buildBody(),
        ),
      ),
    );
  }

  Widget _buildBody() {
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
              onPressed: _loadEpisodes,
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

    if (_episodes.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 60.h),
        children: [
          Icon(Icons.podcasts_rounded, size: 48.sp, color: AppColors.primary),
          SizedBox(height: 12.h),
          Text(
            'لا توجد حلقات في هذه الفئة حاليًا',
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

    final levels = _episodes.expand((episode) => episode.contentLevels).toSet().toList()..sort();
    final visibleEpisodes = _selectedLevel == null
        ? _episodes
        : _episodes.where((episode) => episode.contentLevels
            .any((level) => level.toLowerCase() == _selectedLevel!.toLowerCase())).toList();
    return Column(
      children: [
        if (levels.isNotEmpty)
          SizedBox(
            height: 48.h,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 4.h),
              children: [
                _levelChip('كل المستويات', null),
                ...levels.map((level) => _levelChip(level, level)),
              ],
            ),
          ),
        Expanded(
          child: visibleEpisodes.isEmpty
              ? Center(
                  child: Text(
                    'Ù„Ø§ ÙŠÙˆØ¬Ø¯ Ù…Ø­ØªÙˆÙ‰ Ù„Ù‡Ø°Ø§ Ø§Ù„Ù…Ø³ØªÙˆÙ‰',
                    style: TextStyle(fontSize: 13.sp, color: AppColors.textSecondary, fontFamily: 'IBM'),
                  ),
                )
              : ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 24.h),
            itemCount: visibleEpisodes.length,
            separatorBuilder: (_, _) => SizedBox(height: 14.h),
            itemBuilder: (context, index) => _buildEpisodeCard(visibleEpisodes[index]),
          ),
        ),
      ],
    );
  }

  String? _selectedLevel;

  Widget _levelChip(String label, String? value) {
    final selected = _selectedLevel == value;
    return Padding(
      padding: EdgeInsetsDirectional.only(end: 7.w),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(() => _selectedLevel = value),
        selectedColor: AppColors.primary,
        backgroundColor: Colors.white,
        labelStyle: TextStyle(fontSize: 11.sp, fontWeight: FontWeight.w700,
          color: selected ? Colors.white : AppColors.textSecondary, fontFamily: 'IBM'),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Widget _buildEpisodeCard(PodcastEpisode ep) {
    final hasCover = ep.coverUrl != null && ep.coverUrl!.isNotEmpty;

    return GestureDetector(
      onTap: () => _openEpisode(ep),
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
        child: Row(
          children: [
            SizedBox(
              width: 112.w,
              height: 136.h,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasCover)
                    Image.network(
                      ep.coverUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _fallbackCover(),
                    )
                  else
                    _fallbackCover(),
                  Positioned.fill(
                    child: Container(color: Colors.black.withAlpha(55)),
                  ),
                  if (ep.isAudiobook)
                    PositionedDirectional(
                      start: 7.w,
                      bottom: 7.h,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 7.w,
                          vertical: 4.h,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF4B2E19).withValues(alpha: .92),
                          borderRadius: BorderRadius.circular(9.r),
                          border: Border.all(color: const Color(0xFFD6A755)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.album_rounded, size: 12.sp, color: const Color(0xFFFFD98B)),
                            SizedBox(width: 4.w),
                            Text(
                              'كتاب صوتي',
                              style: TextStyle(
                                color: const Color(0xFFFFE8B2),
                                fontSize: 9.5.sp,
                                fontWeight: FontWeight.w700,
                                fontFamily: 'IBM',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Center(
                    child: Container(
                      width: 36.w,
                      height: 36.w,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(225),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: AppColors.primary,
                        size: 22.sp,
                      ),
                    ),
                  ),
                  if (ep.videoSegments.isNotEmpty)
                    Positioned(
                      top: 8.h,
                      left: 8.w,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6.w,
                          vertical: 3.h,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withAlpha(220),
                          borderRadius: BorderRadius.circular(8.r),
                        ),
                        child: Icon(
                          Icons.videocam_rounded,
                          color: Colors.white,
                          size: 12.sp,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      ep.title,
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
                    SizedBox(height: 4.h),
                    Text(
                      ep.host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        color: AppColors.textSecondary,
                        fontFamily: 'IBM',
                      ),
                    ),
                    if (ep.levelLabel.isNotEmpty) ...[
                      SizedBox(height: 5.h),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(10.r),
                          ),
                          child: Text(ep.levelLabel, maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.sp, fontWeight: FontWeight.w800,
                              color: AppColors.primary, fontFamily: 'IBM')),
                        ),
                      ),
                    ],
                    if (ep.description.trim().isNotEmpty) ...[
                      SizedBox(height: 4.h),
                      Text(
                        ep.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5.sp,
                          color: AppColors.textMuted,
                          fontFamily: 'IBM',
                          height: 1.3,
                        ),
                      ),
                    ],
                    SizedBox(height: 8.h),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8.w,
                            vertical: 3.h,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withAlpha(18),
                            borderRadius: BorderRadius.circular(8.r),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.graphic_eq_rounded,
                                size: 12.sp,
                                color: AppColors.primary,
                              ),
                              SizedBox(width: 4.w),
                              Text(
                                ep.durationFormatted,
                                style: TextStyle(
                                  fontSize: 10.5.sp,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                  fontFamily: 'IBM',
                                ),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.translate_rounded,
                              size: 12.sp,
                              color: AppColors.textSecondary,
                            ),
                            SizedBox(width: 3.w),
                            Text(
                              'نص + ترجمة',
                              style: TextStyle(
                                fontSize: 10.sp,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                                fontFamily: 'IBM',
                              ),
                            ),
                          ],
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
          colors: [Color(0xFF6366F1), Color(0xFF4F46E5)],
        ),
      ),
    );
  }

  Widget _buildShimmer() {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade200,
      highlightColor: Colors.grey.shade100,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 24.h),
        itemCount: 4,
        separatorBuilder: (_, _) => SizedBox(height: 14.h),
        itemBuilder: (_, _) => Container(
          height: 116.h,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18.r),
          ),
        ),
      ),
    );
  }
}
