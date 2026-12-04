import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum NovelIconKind {
  accountTreeRounded,
  addPhotoAlternateOutlined,
  arrowForwardIosRounded,
  arrowForwardRounded,
  autoFixHighRounded,
  autoStoriesRounded,
  bookmarkAddOutlined,
  bookmarkAddRounded,
  bookmarkRounded,
  bookmarksOutlined,
  bookmarksRounded,
  checkCircleOutlineRounded,
  checkRounded,
  chevronLeftRounded,
  chevronRightRounded,
  clearRounded,
  closeRounded,
  collectionsBookmarkOutlined,
  collectionsBookmarkRounded,
  colorizeRounded,
  deleteOutlineRounded,
  downloadForOfflineOutlined,
  dragIndicatorRounded,
  errorOutlineRounded,
  expandLessRounded,
  expandMoreRounded,
  forward5Rounded,
  fullscreenRounded,
  gpsFixedRounded,
  graphicEqRounded,
  groups2Rounded,
  highlightRounded,
  imageRounded,
  infoOutlineRounded,
  layersRounded,
  lightbulbOutlineRounded,
  lockOutlineRounded,
  lockRounded,
  menuBookRounded,
  noteRounded,
  openInNewRounded,
  pauseCircleFilledRounded,
  personPinCircleRounded,
  personRounded,
  pictureAsPdfRounded,
  playCircleFillRounded,
  quizRounded,
  recordVoiceOverRounded,
  refreshRounded,
  removeRounded,
  replay5Rounded,
  replayCircleFilledRounded,
  schoolRounded,
  searchRounded,
  signalWifiBadRounded,
  skipNextRounded,
  southRounded,
  stickyNote2Outlined,
  summarizeRounded,
  surroundSoundRounded,
  textDecrease,
  textIncrease,
  translateRounded,
  tuneRounded,
  verifiedRounded,
  videocamOffOutlined,
  videocamRounded,
  volumeDownRounded,
  volumeOffOutlined,
  volumeUpRounded,
  wifiOffRounded,
  workspacePremiumRounded,
}

class NovelIcon extends StatelessWidget {
  const NovelIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
  });

  final NovelIconKind icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final svg = _svgIcon;
    if (svg != null) {
      return SvgPicture.string(
        svg,
        width: size,
        height: size,
        colorFilter: color == null
            ? null
            : ColorFilter.mode(color!, BlendMode.srcIn),
        semanticsLabel: semanticLabel,
      );
    }
    final iconData = _flutterIcon;
    if (iconData == null) {
      throw StateError('No vector asset is defined for $icon.');
    }
    return Icon(
      iconData,
      size: size,
      color: color,
      semanticLabel: semanticLabel,
    );
  }

  String? get _svgIcon => switch (icon) {
    NovelIconKind.bookmarkAddOutlined ||
    NovelIconKind.bookmarkAddRounded => _bookmarkAddSvg,
    NovelIconKind.bookmarkRounded => _bookmarkSvg,
    NovelIconKind.bookmarksOutlined ||
    NovelIconKind.bookmarksRounded ||
    NovelIconKind.collectionsBookmarkOutlined ||
    NovelIconKind.collectionsBookmarkRounded => _bookmarksSvg,
    NovelIconKind.groups2Rounded => _groupsSvg,
    NovelIconKind.personRounded ||
    NovelIconKind.personPinCircleRounded => _personSvg,
    NovelIconKind.accountTreeRounded => _relationshipsSvg,
    _ => null,
  };

  static const _bookmarkAddSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M6.5 3.5h11v17l-5.5-3.3-5.5 3.3z" fill="none" stroke="#475569" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8"/>
  <path d="M12 7v5m-2.5-2.5h5" fill="none" stroke="#475569" stroke-linecap="round" stroke-width="1.8"/>
</svg>
''';

  static const _bookmarkSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M6.5 3.5h11v17l-5.5-3.3-5.5 3.3z" fill="#475569" stroke="#475569" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5"/>
</svg>
''';

  static const _bookmarksSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M9 4.5h10v15l-5-3-5 3z" fill="none" stroke="#475569" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.7"/>
  <path d="M5 7.5h10v12l-5-3-5 3z" fill="#fff" stroke="#475569" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.7"/>
</svg>
''';

  static const _groupsSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6Zm7-1a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5ZM3.5 19v-1.2A4.8 4.8 0 0 1 8.3 13h1.4a4.8 4.8 0 0 1 4.8 4.8V19h-11Zm12.2-5.8a4.2 4.2 0 0 1 4.8 4.2V19h-3.8v-1.2a6.7 6.7 0 0 0-1-3.6Z" fill="#475569"/>
</svg>
''';

  static const _personSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm-7 8v-1.2A5.8 5.8 0 0 1 10.8 13h2.4a5.8 5.8 0 0 1 5.8 5.8V20H5Z" fill="#475569"/>
</svg>
''';

  static const _relationshipsSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <circle cx="6" cy="6" r="2.5" fill="none" stroke="#475569" stroke-width="1.8"/>
  <circle cx="18" cy="6" r="2.5" fill="none" stroke="#475569" stroke-width="1.8"/>
  <circle cx="12" cy="18" r="2.5" fill="none" stroke="#475569" stroke-width="1.8"/>
  <path d="M8.2 7.5 10.8 16m5-8.5L13.2 16M8.5 6h7" fill="none" stroke="#475569" stroke-linecap="round" stroke-width="1.8"/>
</svg>
''';

  IconData? get _flutterIcon => switch (icon) {
    NovelIconKind.accountTreeRounded ||
    NovelIconKind.bookmarkAddOutlined ||
    NovelIconKind.bookmarkAddRounded ||
    NovelIconKind.bookmarkRounded ||
    NovelIconKind.bookmarksOutlined ||
    NovelIconKind.bookmarksRounded ||
    NovelIconKind.collectionsBookmarkOutlined ||
    NovelIconKind.collectionsBookmarkRounded ||
    NovelIconKind.groups2Rounded ||
    NovelIconKind.personRounded ||
    NovelIconKind.personPinCircleRounded => null,
    NovelIconKind.addPhotoAlternateOutlined =>
      Icons.add_photo_alternate_outlined,
    NovelIconKind.arrowForwardIosRounded => Icons.arrow_forward_ios_rounded,
    NovelIconKind.arrowForwardRounded => Icons.arrow_forward_rounded,
    NovelIconKind.autoFixHighRounded => Icons.auto_fix_high_rounded,
    NovelIconKind.autoStoriesRounded => Icons.auto_stories_rounded,
    NovelIconKind.checkCircleOutlineRounded =>
      Icons.check_circle_outline_rounded,
    NovelIconKind.checkRounded => Icons.check_rounded,
    NovelIconKind.chevronLeftRounded => Icons.chevron_left_rounded,
    NovelIconKind.chevronRightRounded => Icons.chevron_right_rounded,
    NovelIconKind.clearRounded => Icons.clear_rounded,
    NovelIconKind.closeRounded => Icons.close_rounded,
    NovelIconKind.colorizeRounded => Icons.colorize_rounded,
    NovelIconKind.deleteOutlineRounded => Icons.delete_outline_rounded,
    NovelIconKind.downloadForOfflineOutlined =>
      Icons.download_for_offline_outlined,
    NovelIconKind.dragIndicatorRounded => Icons.drag_indicator_rounded,
    NovelIconKind.errorOutlineRounded => Icons.error_outline_rounded,
    NovelIconKind.expandLessRounded => Icons.expand_less_rounded,
    NovelIconKind.expandMoreRounded => Icons.expand_more_rounded,
    NovelIconKind.forward5Rounded => Icons.forward_5_rounded,
    NovelIconKind.fullscreenRounded => Icons.fullscreen_rounded,
    NovelIconKind.gpsFixedRounded => Icons.gps_fixed_rounded,
    NovelIconKind.graphicEqRounded => Icons.graphic_eq_rounded,
    NovelIconKind.highlightRounded => Icons.highlight_rounded,
    NovelIconKind.imageRounded => Icons.image_rounded,
    NovelIconKind.infoOutlineRounded => Icons.info_outline_rounded,
    NovelIconKind.layersRounded => Icons.layers_rounded,
    NovelIconKind.lightbulbOutlineRounded => Icons.lightbulb_outline_rounded,
    NovelIconKind.lockOutlineRounded => Icons.lock_outline_rounded,
    NovelIconKind.lockRounded => Icons.lock_rounded,
    NovelIconKind.menuBookRounded => Icons.menu_book_rounded,
    NovelIconKind.noteRounded => Icons.note_rounded,
    NovelIconKind.openInNewRounded => Icons.open_in_new_rounded,
    NovelIconKind.pauseCircleFilledRounded => Icons.pause_circle_filled_rounded,
    NovelIconKind.pictureAsPdfRounded => Icons.picture_as_pdf_rounded,
    NovelIconKind.playCircleFillRounded => Icons.play_circle_fill_rounded,
    NovelIconKind.quizRounded => Icons.quiz_rounded,
    NovelIconKind.recordVoiceOverRounded => Icons.record_voice_over_rounded,
    NovelIconKind.refreshRounded => Icons.refresh_rounded,
    NovelIconKind.removeRounded => Icons.remove_rounded,
    NovelIconKind.replay5Rounded => Icons.replay_5_rounded,
    NovelIconKind.replayCircleFilledRounded =>
      Icons.replay_circle_filled_rounded,
    NovelIconKind.schoolRounded => Icons.school_rounded,
    NovelIconKind.searchRounded => Icons.search_rounded,
    NovelIconKind.signalWifiBadRounded => Icons.signal_wifi_bad_rounded,
    NovelIconKind.skipNextRounded => Icons.skip_next_rounded,
    NovelIconKind.southRounded => Icons.south_rounded,
    NovelIconKind.stickyNote2Outlined => Icons.sticky_note_2_outlined,
    NovelIconKind.summarizeRounded => Icons.summarize_rounded,
    NovelIconKind.surroundSoundRounded => Icons.surround_sound_rounded,
    NovelIconKind.textDecrease => Icons.text_decrease,
    NovelIconKind.textIncrease => Icons.text_increase,
    NovelIconKind.translateRounded => Icons.translate_rounded,
    NovelIconKind.tuneRounded => Icons.tune_rounded,
    NovelIconKind.verifiedRounded => Icons.verified_rounded,
    NovelIconKind.videocamOffOutlined => Icons.videocam_off_outlined,
    NovelIconKind.videocamRounded => Icons.videocam_rounded,
    NovelIconKind.volumeDownRounded => Icons.volume_down_rounded,
    NovelIconKind.volumeOffOutlined => Icons.volume_off_outlined,
    NovelIconKind.volumeUpRounded => Icons.volume_up_rounded,
    NovelIconKind.wifiOffRounded => Icons.wifi_off_rounded,
    NovelIconKind.workspacePremiumRounded => Icons.workspace_premium_rounded,
  };
}
