import 'dart:convert';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../domain/entities/podcast_entity.dart';

class PodcastEpisodeIntroSheet {
  static Future<bool?> show(BuildContext context, PodcastEpisode episode) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _PodcastEpisodeIntroSheet(episode: episode),
    );
  }
}

class _PodcastEpisodeIntroSheet extends StatefulWidget {
  const _PodcastEpisodeIntroSheet({required this.episode});

  final PodcastEpisode episode;

  @override
  State<_PodcastEpisodeIntroSheet> createState() => _PodcastEpisodeIntroSheetState();
}

class _PodcastEpisodeIntroSheetState extends State<_PodcastEpisodeIntroSheet> {
  static final Map<String, Map<String, dynamic>> _metadataCache = {};
  Map<String, dynamic> _fileInfo = const {};
  bool _loadingFileInfo = false;

  PodcastEpisode get episode => widget.episode;

  @override
  void initState() {
    super.initState();
    if (episode.textFileUrl?.trim().isNotEmpty == true &&
        (episode.overview.isEmpty || episode.topics.isEmpty || episode.chapterSummaries.isEmpty)) {
      _loadFileInfo();
    }
  }

  Future<void> _loadFileInfo() async {
    final url = episode.textFileUrl!.trim();
    if (!url.startsWith('http')) return;
    final cached = _metadataCache[url];
    if (cached != null) {
      _fileInfo = cached;
      return;
    }
    setState(() => _loadingFileInfo = true);
    try {
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) return;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
      if (decoded is Map && mounted) {
        final metadata = Map<String, dynamic>.from(decoded);
        _metadataCache[url] = metadata;
        setState(() => _fileInfo = metadata);
      }
    } catch (_) {
      // The transcript can still be loaded in the reader when playback starts.
    } finally {
      if (mounted) setState(() => _loadingFileInfo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chapters = episode.chapterSummaries.isNotEmpty
        ? episode.chapterSummaries
        : _chapterList(_fileInfo['chapter_summaries'] ?? _fileInfo['chapters']);
    final overview = episode.overview.trim().isNotEmpty
        ? episode.overview.trim()
        : (_fileInfo['overview'] ?? _fileInfo['book_overview'] ?? _fileInfo['book_summary'] ?? _fileInfo['introduction'] ?? _fileInfo['about'] ?? _fileInfo['summary'] ?? episode.description).toString().trim();
    final topics = episode.topics.trim().isNotEmpty
        ? episode.topics.trim()
        : (_fileInfo['topics'] ?? _fileInfo['content_topics'] ?? _fileInfo['what_it_covers'] ?? _fileInfo['subject'] ?? '').toString().trim();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .82),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26.r)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 6.h),
                child: Container(width: 42.w, height: 4.h,
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(8.r))),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(22.w, 12.h, 22.w, 16.h),
                  children: [
                    Row(
                      children: [
                        Container(width: 48.w, height: 48.w,
                          decoration: BoxDecoration(color: episode.isAudiobook
                              ? const Color(0xFF70451F).withValues(alpha: .12)
                              : AppColors.primary.withValues(alpha: .10), shape: BoxShape.circle),
                          child: Icon(episode.isAudiobook ? Icons.album_rounded : Icons.podcasts_rounded,
                            color: episode.isAudiobook ? const Color(0xFF8A5A28) : AppColors.primary),
                        ),
                        SizedBox(width: 12.w),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(episode.isAudiobook ? 'كتاب صوتي' : 'بودكاست',
                            style: TextStyle(fontSize: 11.sp, color: AppColors.primary, fontWeight: FontWeight.w700, fontFamily: 'IBM')),
                          SizedBox(height: 3.h),
                          Text(episode.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 18.sp, color: AppColors.textPrimary, fontWeight: FontWeight.w800, fontFamily: 'IBM')),
                        ])),
                      ],
                    ),
                    if (episode.contentLevels.isNotEmpty) ...[
                      SizedBox(height: 12.h),
                      Wrap(spacing: 7.w, runSpacing: 6.h, children: episode.contentLevels.map((level) =>
                        Container(padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                          decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(20.r)),
                          child: Text(level, style: TextStyle(color: AppColors.primary, fontSize: 11.sp, fontWeight: FontWeight.w700)),
                        )).toList()),
                    ],
                    if (overview.isNotEmpty) _section('نبذة عن المحتوى', overview, Icons.auto_stories_rounded),
                    if (topics.isNotEmpty) _section('بيتكلم عن إيه؟', topics, Icons.lightbulb_outline_rounded),
                    if (chapters.isNotEmpty) ...[
                      SizedBox(height: 16.h),
                      Text('ملخص الفصول', style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: AppColors.textPrimary, fontFamily: 'IBM')),
                      SizedBox(height: 8.h),
                      ...chapters.asMap().entries.map((entry) {
                        final chapter = entry.value;
                        final title = (chapter['title'] ?? chapter['chapter'] ?? 'الفصل ${entry.key + 1}').toString();
                        final summary = (chapter['summary'] ?? chapter['overview'] ?? chapter['description'] ?? '').toString();
                        if (summary.trim().isEmpty) return const SizedBox.shrink();
                        return Container(
                          margin: EdgeInsets.only(bottom: 8.h),
                          padding: EdgeInsets.all(12.w),
                          decoration: BoxDecoration(color: const Color(0xFFF8F7F4), borderRadius: BorderRadius.circular(14.r), border: Border.all(color: AppColors.border)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(title, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: AppColors.textPrimary, fontFamily: 'IBM')),
                            SizedBox(height: 4.h),
                            Text(summary, style: TextStyle(fontSize: 11.5.sp, height: 1.55, color: AppColors.textSecondary, fontFamily: 'IBM')),
                          ]),
                        );
                      }),
                    ],
                    if (_loadingFileInfo && overview.isEmpty && chapters.isEmpty)
                      const Center(child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator())),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 14.h),
                child: SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('ابدأ الاستماع'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 13.h), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.r))),
                )),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _chapterList(dynamic raw) {
    dynamic value = raw;
    if (value is String) {
      try { value = jsonDecode(value); } catch (_) { return const []; }
    }
    if (value is Map) {
      return value.entries.map((entry) {
        final content = entry.value;
        return <String, dynamic>{
          'title': entry.key.toString(),
          'summary': content is Map
              ? (content['summary'] ?? content['overview'] ?? content['description'] ?? '').toString()
              : content.toString(),
        };
      }).toList();
    }
    if (value is! List) return const [];
    return value.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Widget _section(String title, String body, IconData icon) => Padding(
    padding: EdgeInsets.only(top: 18.h),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, size: 17.sp, color: AppColors.primary), SizedBox(width: 6.w),
        Text(title, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: AppColors.textPrimary, fontFamily: 'IBM'))]),
      SizedBox(height: 6.h),
      Text(body, style: TextStyle(fontSize: 12.sp, height: 1.55, color: AppColors.textSecondary, fontFamily: 'IBM')),
    ]),
  );
}
