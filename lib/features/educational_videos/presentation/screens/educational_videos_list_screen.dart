import 'dart:async';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../data/repositories/educational_videos_repository.dart';
import '../../domain/entities/educational_video_entity.dart';
import 'educational_video_player_screen.dart';

class EducationalVideosListScreen extends StatefulWidget {
  const EducationalVideosListScreen({super.key});

  @override
  State<EducationalVideosListScreen> createState() =>
      _EducationalVideosListScreenState();
}

class _EducationalVideosListScreenState
    extends State<EducationalVideosListScreen> {
  final EducationalVideosRepository _repo = EducationalVideosRepository();
  List<EducationalVideoEntity> _videos = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final list = await _repo.fetchVideos();
    if (mounted) {
      setState(() {
        _videos = list;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          title: Text(
            'فيديوهات ومقابلات تعليمية',
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 17.sp,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _videos.isEmpty
                      ? Center(
                          child: Text(
                            'لا توجد فيديوهات تعليمية متاحة حاليًا.',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 14.sp,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: EdgeInsets.all(20.w),
                            itemCount: _videos.length,
                            separatorBuilder: (_, _) => SizedBox(height: 14.h),
                            itemBuilder: (context, index) {
                              final v = _videos[index];
                              return _VideoListCard(
                                video: v,
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          EducationalVideoPlayerScreen(video: v),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoListCard extends StatelessWidget {
  const _VideoListCard({required this.video, required this.onTap});

  final EducationalVideoEntity video;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18.r),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(color: AppColors.border.withAlpha(100)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(10),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              SizedBox(
                width: 126.w,
                height: 98.h,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (video.thumbnailUrl != null &&
                        video.thumbnailUrl!.isNotEmpty)
                      Image.network(
                        video.thumbnailUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _placeholderThumb(),
                      )
                    else
                      _placeholderThumb(),
                    Center(
                      child: Container(
                        width: 36.w,
                        height: 36.w,
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(220),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    if (video.durationSeconds > 0)
                      Positioned(
                        bottom: 6.h,
                        left: 6.w,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 6.w,
                            vertical: 2.h,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(170),
                            borderRadius: BorderRadius.circular(6.r),
                          ),
                          child: Text(
                            video.durationFormatted,
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 10.sp,
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(12.w),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 4.h),
                      if (video.speakerName.isNotEmpty)
                        Text(
                          video.speakerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11.5.sp,
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      SizedBox(height: 2.h),
                      Text(
                        'ترجمة تفاعلية متزامنة • اضغط على أي كلمة',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 10.5.sp,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholderThumb() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: const Icon(
          Icons.ondemand_video_rounded,
          color: Colors.white54,
          size: 32,
        ),
      );
}
