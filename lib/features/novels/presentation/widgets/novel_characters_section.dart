import 'package:material_ui/material_ui.dart';
import 'novel_icons.dart';
import 'novel_investigation_board.dart';

import '../../domain/novel_entities.dart';

class NovelCharactersSection extends StatelessWidget {
  const NovelCharactersSection({
    required this.characters,
    required this.relationships,
    super.key,
  });

  final List<NovelCharacter> characters;
  final List<NovelCharacterRelationship> relationships;

  Future<void> _showCharacters(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (context) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: .72,
          minChildSize: .42,
          maxChildSize: 1.0,
          snap: true,
          snapSizes: const [.72, 1.0],
          builder: (context, scrollController) => _NovelCharactersSheet(
            characters: characters,
            relationships: relationships,
            scrollController: scrollController,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (characters.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      child: Material(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => _showCharacters(context),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDBEAFE),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const NovelIcon(
                    NovelIconKind.groups2Rounded,
                    color: Color(0xFF1D4ED8),
                    size: 23,
                  ),
                ),
                const SizedBox(width: 11),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'شخصيات الرواية',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF172033),
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'نبذة عن الشخصيات وخريطة علاقاتهم',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1D4ED8),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${characters.length}',
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const NovelIcon(
                  NovelIconKind.chevronLeftRounded,
                  color: Color(0xFF475569),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NovelCharactersSheet extends StatefulWidget {
  const _NovelCharactersSheet({
    required this.characters,
    required this.relationships,
    required this.scrollController,
  });

  final List<NovelCharacter> characters;
  final List<NovelCharacterRelationship> relationships;
  final ScrollController scrollController;

  @override
  State<_NovelCharactersSheet> createState() => _NovelCharactersSheetState();
}

class _NovelCharactersSheetState extends State<_NovelCharactersSheet> {
  static const _ink = Color(0xFF172033);
  static const _secondaryInk = Color(0xFF475569);
  final Set<String> _expandedCharacters = {};
  bool _showRelationships = false;

  void _selectSection(bool showRelationships) {
    if (_showRelationships == showRelationships) return;
    setState(() => _showRelationships = showRelationships);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.scrollController.hasClients) {
        widget.scrollController.jumpTo(0);
      }
    });
  }

  Widget _sectionTab({
    required String label,
    required int count,
    required bool selected,
    required Color activeColor,
    required Color inactiveColor,
    required VoidCallback onTap,
  }) => Expanded(
    child: Material(
      color: selected ? activeColor : Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : inactiveColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : inactiveColor,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _sectionTabs() {
    final isDark = _showRelationships;
    final inactiveColor = isDark ? const Color(0xFF94A3B8) : _secondaryInk;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF151E32) : const Color(0xFFE2E8F0),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            _sectionTab(
              label: 'الشخصيات',
              count: widget.characters.length,
              selected: !_showRelationships,
              activeColor: const Color(0xFF1D4ED8),
              inactiveColor: inactiveColor,
              onTap: () => _selectSection(false),
            ),
            _sectionTab(
              label: 'علاقات القصة',
              count: widget.relationships.length,
              selected: _showRelationships,
              activeColor: const Color(0xFFDC2626),
              inactiveColor: inactiveColor,
              onTap: () => _selectSection(true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _characterCard(NovelCharacter character) {
    final isExpanded = _expandedCharacters.contains(character.id);
    final biography = character.biography.trim();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const NovelIcon(
                  NovelIconKind.personRounded,
                  color: Color(0xFF1D4ED8),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      character.name,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    if (character.originalName?.isNotEmpty ?? false)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          character.originalName!,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _secondaryInk,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            character.roleSummary,
            textDirection: TextDirection.rtl,
            style: const TextStyle(
              fontFamily: 'IBM',
              fontSize: 13,
              height: 1.7,
              color: Color(0xFF334155),
            ),
          ),
          if (biography.isNotEmpty) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () {
                  setState(() {
                    if (isExpanded) {
                      _expandedCharacters.remove(character.id);
                    } else {
                      _expandedCharacters.add(character.id);
                    }
                  });
                },
                icon: NovelIcon(
                  isExpanded
                      ? NovelIconKind.expandLessRounded
                      : NovelIconKind.expandMoreRounded,
                  size: 19,
                ),
                label: Text(isExpanded ? 'عرض أقل' : 'عرض المزيد'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF1D4ED8),
                  textStyle: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              child: isExpanded
                  ? Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        biography,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 13,
                          height: 1.75,
                          color: Color(0xFF334155),
                        ),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ],
      ),
    );
  }

  Widget _characterList() => ListView(
    controller: widget.scrollController,
    padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
    children: [
      for (var index = 0; index < widget.characters.length; index++) ...[
        _characterCard(widget.characters[index]),
        if (index != widget.characters.length - 1) const SizedBox(height: 10),
      ],
    ],
  );

  Widget _relationshipList() => ListView(
    controller: widget.scrollController,
    padding: const EdgeInsets.fromLTRB(14, 2, 14, 28),
    children: [
      NovelInvestigationBoard(
        characters: widget.characters,
        relationships: widget.relationships,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final isDarkBoard = _showRelationships;
    final sheetBg = isDarkBoard
        ? const Color(0xFF070B14)
        : const Color(0xFFF8FAFC);
    final headerInk = isDarkBoard ? const Color(0xFFF8FAFC) : _ink;
    final subInk = isDarkBoard ? const Color(0xFF94A3B8) : _secondaryInk;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          width: double.infinity,
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: isDarkBoard
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 13, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isDarkBoard
                                ? 'غرفة التحقيق والعلاقات'
                                : 'ملف الشخصيات',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: headerInk,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'اسحب للأعلى لفتح الدليل في صفحة كاملة',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 12,
                              color: subInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'إغلاق',
                      onPressed: () => Navigator.pop(context),
                      icon: NovelIcon(
                        NovelIconKind.closeRounded,
                        color: subInk,
                      ),
                    ),
                  ],
                ),
              ),
              _sectionTabs(),
              Divider(
                height: 1,
                color: isDarkBoard
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFE2E8F0),
              ),
              Expanded(
                child: _showRelationships
                    ? _relationshipList()
                    : _characterList(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
