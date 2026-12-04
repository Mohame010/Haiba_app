import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/novel_entities.dart';
import 'novel_icons.dart';

class NovelInvestigationBoard extends StatefulWidget {
  const NovelInvestigationBoard({
    super.key,
    required this.characters,
    required this.relationships,
  });

  final List<NovelCharacter> characters;
  final List<NovelCharacterRelationship> relationships;

  @override
  State<NovelInvestigationBoard> createState() =>
      _NovelInvestigationBoardState();
}

class _NovelInvestigationBoardState extends State<NovelInvestigationBoard> {
  String? _selectedCharacterId;
  String? _selectedRelationshipId;

  Map<String, NovelCharacter> get _charactersById => {
    for (final c in widget.characters) c.id: c,
  };

  List<NovelCharacterRelationship> get _validConnections => widget.relationships
      .where(
        (r) =>
            _charactersById.containsKey(r.sourceCharacterId) &&
            _charactersById.containsKey(r.targetCharacterId),
      )
      .toList(growable: false);

  List<NovelCharacter> get _involvedCharacters {
    final ids = <String>{};
    for (final r in _validConnections) {
      ids.add(r.sourceCharacterId);
      ids.add(r.targetCharacterId);
    }
    return widget.characters
        .where((c) => ids.contains(c.id))
        .toList(growable: false);
  }

  List<NovelCharacterRelationship> get _filteredConnections {
    final selected = _selectedCharacterId;
    if (selected == null) return _validConnections;
    return _validConnections
        .where(
          (r) =>
              r.sourceCharacterId == selected || r.targetCharacterId == selected,
        )
        .toList(growable: false);
  }

  void _toggleCharacter(String id) {
    setState(() {
      if (_selectedCharacterId == id) {
        _selectedCharacterId = null;
      } else {
        _selectedCharacterId = id;
      }
      _selectedRelationshipId = null;
    });
  }

  void _toggleRelationship(String id) {
    setState(() {
      _selectedRelationshipId = _selectedRelationshipId == id ? null : id;
    });
  }

  Future<void> _openLandscapeNetwork(
    BuildContext context,
    List<NovelCharacter> involved,
    List<NovelCharacterRelationship> connections,
  ) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _LandscapeInvestigationNetworkScreen(
          characters: involved,
          connections: connections,
          charactersById: _charactersById,
          initialSelectedCharacterId: _selectedCharacterId,
          initialSelectedRelationshipId: _selectedRelationshipId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final byId = _charactersById;
    final allConnections = _validConnections;
    final filtered = _filteredConnections;
    final involved = _involvedCharacters;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0B1120),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF1E293B), width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _InvestigationGridPainter()),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildBoardHeader(
                  suspectCount: involved.length,
                  threadCount: allConnections.length,
                ),
                const SizedBox(height: 14),
                if (allConnections.isEmpty)
                  _buildEmptyBoard()
                else ...[
                  if (involved.isNotEmpty) ...[
                    _buildCharacterFilterStrip(involved),
                    const SizedBox(height: 14),
                  ],
                  _InvestigationNetworkCanvas(
                    characters: involved,
                    connections: allConnections,
                    selectedCharacterId: _selectedCharacterId,
                    selectedRelationshipId: _selectedRelationshipId,
                    onTapCharacter: _toggleCharacter,
                    onExpandFullscreen: () => _openLandscapeNetwork(
                      context,
                      involved,
                      allConnections,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Container(
                        width: 4,
                        height: 16,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selectedCharacterId == null
                              ? 'ملفات الخيوط والأدلة (${filtered.length})'
                              : 'خيوط متصلة بـ ${byId[_selectedCharacterId]?.name ?? ''} (${filtered.length})',
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFF8FAFC),
                          ),
                        ),
                      ),
                      if (_selectedCharacterId != null ||
                          _selectedRelationshipId != null)
                        GestureDetector(
                          onTap: () => setState(() {
                            _selectedCharacterId = null;
                            _selectedRelationshipId = null;
                          }),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFF334155),
                              ),
                            ),
                            child: const Text(
                              'إعادة ضبط',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 370;
                      return Column(
                        children: [
                          for (var i = 0; i < filtered.length; i++) ...[
                            _EvidenceDossierCard(
                              index: i + 1,
                              relationship: filtered[i],
                              source: byId[filtered[i].sourceCharacterId]!,
                              target: byId[filtered[i].targetCharacterId]!,
                              compact: compact,
                              isHighlighted:
                                  _selectedRelationshipId == filtered[i].id,
                              onTap: () => _toggleRelationship(filtered[i].id),
                            ),
                            if (i != filtered.length - 1)
                              const SizedBox(height: 10),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBoardHeader({
    required int suspectCount,
    required int threadCount,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1F2937)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFFEF4444).withValues(alpha: 0.38),
              ),
            ),
            child: const Center(
              child: NovelIcon(
                NovelIconKind.accountTreeRounded,
                color: Color(0xFFF87171),
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'لوحة التحقيق وشبكة الخيوط',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFF8FAFC),
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'تتبع ارتباطات الشخصيات ونقاط التحول في القضية',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 11,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF7F1D1D).withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.45),
                  ),
                ),
                child: const Text(
                  'ملف نشط',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFFCA5A5),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$suspectCount أطراف | $threadCount خيوط',
                style: const TextStyle(
                  fontFamily: 'IBM',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCharacterFilterStrip(List<NovelCharacter> involved) {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        children: [
          _BoardFilterPill(
            label: 'كل الخيوط',
            selected: _selectedCharacterId == null,
            onTap: () => setState(() {
              _selectedCharacterId = null;
              _selectedRelationshipId = null;
            }),
          ),
          const SizedBox(width: 7),
          for (final character in involved) ...[
            _BoardFilterPill(
              label: character.name,
              selected: _selectedCharacterId == character.id,
              onTap: () => _toggleCharacter(character.id),
            ),
            const SizedBox(width: 7),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyBoard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1F2937)),
      ),
      child: const Column(
        children: [
          NovelIcon(
            NovelIconKind.accountTreeRounded,
            size: 32,
            color: Color(0xFF64748B),
          ),
          SizedBox(height: 10),
          Text(
            'لا توجد خيوط مسجلة في ملف التحقيق بعد',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFFE2E8F0),
            ),
          ),
          SizedBox(height: 4),
          Text(
            'سيظهر هنا مخطط الخيوط الحمراء وملفات الارتباط فور إضافة علاقات الرواية.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 12,
              color: Color(0xFF94A3B8),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoardFilterPill extends StatelessWidget {
  const _BoardFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFDC2626) : const Color(0xFF151E32),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? const Color(0xFFF87171)
                  : const Color(0xFF334155),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : const Color(0xFFCBD5E1),
            ),
          ),
        ),
      ),
    );
  }
}

class _InvestigationNetworkCanvas extends StatelessWidget {
  const _InvestigationNetworkCanvas({
    required this.characters,
    required this.connections,
    required this.selectedCharacterId,
    required this.selectedRelationshipId,
    required this.onTapCharacter,
    this.onExpandFullscreen,
  });

  final List<NovelCharacter> characters;
  final List<NovelCharacterRelationship> connections;
  final String? selectedCharacterId;
  final String? selectedRelationshipId;
  final ValueChanged<String> onTapCharacter;
  final VoidCallback? onExpandFullscreen;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 340,
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = characters.length;
          final canvasWidth = math.max(constraints.maxWidth, count * 98.0);
          final canvasHeight = math.max(constraints.maxHeight, count * 46.0);
          final center = Offset(canvasWidth / 2, canvasHeight / 2);
          final radiusX = math.max(110.0, canvasWidth * 0.37);
          final radiusY = math.max(105.0, canvasHeight * 0.34);

          final nodePositions = <String, Offset>{};
          for (var i = 0; i < count; i++) {
            final angle = count == 1
                ? -math.pi / 2
                : (-math.pi / 2) + (2 * math.pi * i / count);
            final x = center.dx + radiusX * math.cos(angle);
            final y = center.dy + radiusY * math.sin(angle);
            nodePositions[characters[i].id] = Offset(x, y);
          }

          return Stack(
            children: [
              InteractiveViewer(
                constrained: false,
                boundaryMargin: const EdgeInsets.all(40),
                minScale: 0.65,
                maxScale: 2.2,
                child: SizedBox(
                  width: canvasWidth,
                  height: canvasHeight,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _RedThreadPainter(
                            connections: connections,
                            nodePositions: nodePositions,
                            selectedCharacterId: selectedCharacterId,
                            selectedRelationshipId: selectedRelationshipId,
                          ),
                        ),
                      ),
                      for (var i = 0; i < count; i++)
                        _buildPinnedNode(
                          character: characters[i],
                          position: nodePositions[characters[i].id]!,
                          tilt: (i.isEven ? -0.025 : 0.025),
                        ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 9,
                right: 11,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF020617).withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF1E293B)),
                  ),
                  child: const Text(
                    'اسحب وحرك الشبكة أو اضغط على أي طرف',
                    style: TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 10,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ),
              if (onExpandFullscreen != null)
                Positioned(
                  top: 8,
                  left: 10,
                  child: Material(
                    color: const Color(0xFF1E293B).withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(9),
                    child: InkWell(
                      onTap: onExpandFullscreen,
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            NovelIcon(
                              NovelIconKind.fullscreenRounded,
                              size: 15,
                              color: Color(0xFFF8FAFC),
                            ),
                            SizedBox(width: 4),
                            Text(
                              'تكبير الشبكة',
                              style: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFF8FAFC),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPinnedNode({
    required NovelCharacter character,
    required Offset position,
    required double tilt,
  }) {
    final isSelected = selectedCharacterId == character.id;
    final isRelated =
        selectedCharacterId == null ||
        isSelected ||
        connections.any(
          (r) =>
              (r.sourceCharacterId == selectedCharacterId &&
                  r.targetCharacterId == character.id) ||
              (r.targetCharacterId == selectedCharacterId &&
                  r.sourceCharacterId == character.id),
        );

    const cardWidth = 98.0;
    const cardHeight = 46.0;

    return Positioned(
      left: position.dx - (cardWidth / 2),
      top: position.dy - (cardHeight / 2),
      child: Transform.rotate(
        angle: tilt,
        child: GestureDetector(
          onTap: () => onTapCharacter(character.id),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: isRelated ? 1.0 : 0.35,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.topCenter,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: cardWidth,
                  constraints: const BoxConstraints(minHeight: cardHeight),
                  padding: const EdgeInsets.fromLTRB(7, 10, 7, 6),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF7F1D1D)
                        : const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFFF87171)
                          : const Color(0xFF475569),
                      width: isSelected ? 1.6 : 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isSelected
                            ? const Color(0x66EF4444)
                            : const Color(0x55000000),
                        blurRadius: isSelected ? 12 : 7,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Text(
                    character.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 10.5,
                      height: 1.25,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFF8FAFC),
                    ),
                  ),
                ),
                Positioned(
                  top: -5,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFFEF4444),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF0F172A),
                        width: 1.5,
                      ),
                      boxShadow: const [
                        BoxShadow(color: Color(0x66000000), blurRadius: 3),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EvidenceDossierCard extends StatelessWidget {
  const _EvidenceDossierCard({
    required this.index,
    required this.relationship,
    required this.source,
    required this.target,
    required this.compact,
    required this.isHighlighted,
    required this.onTap,
  });

  final int index;
  final NovelCharacterRelationship relationship;
  final NovelCharacter source;
  final NovelCharacter target;
  final bool compact;
  final bool isHighlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final code = index.toString().padLeft(2, '0');
    return Material(
      color: isHighlighted ? const Color(0xFF1A2238) : const Color(0xFF131B2E),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isHighlighted
                  ? const Color(0xFFEF4444)
                  : const Color(0xFF263147),
              width: isHighlighted ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      'خيط #$code',
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      relationship.relationshipLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFFBBF24),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!compact)
                Row(
                  textDirection: TextDirection.ltr,
                  children: [
                    Expanded(child: _SuspectMiniCard(character: source)),
                    _ThreadConnector(
                      label: relationship.relationshipLabel,
                      compact: false,
                    ),
                    Expanded(child: _SuspectMiniCard(character: target)),
                  ],
                )
              else
                Column(
                  children: [
                    _SuspectMiniCard(character: source),
                    _ThreadConnector(
                      label: relationship.relationshipLabel,
                      compact: true,
                    ),
                    _SuspectMiniCard(character: target),
                  ],
                ),
              if (relationship.impactSummary.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B1120),
                    borderRadius: BorderRadius.circular(11),
                    border: const Border(
                      right: BorderSide(color: Color(0xFFF59E0B), width: 3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'ملاحظة المحقق: أثر العلاقة في القصة',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFFCD34D),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        relationship.impactSummary,
                        textDirection: TextDirection.rtl,
                        style: const TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 12,
                          height: 1.6,
                          color: Color(0xFFE2E8F0),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SuspectMiniCard extends StatelessWidget {
  const _SuspectMiniCard({required this.character});

  final NovelCharacter character;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: Color(0xFFEF4444),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  character.name,
                  textDirection: TextDirection.rtl,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFF8FAFC),
                  ),
                ),
                if (character.originalName?.isNotEmpty ?? false)
                  Text(
                    character.originalName!,
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'IBM',
                      fontSize: 10,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThreadConnector extends StatelessWidget {
  const _ThreadConnector({required this.label, required this.compact});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Container(width: 2, height: 8, color: const Color(0xFFEF4444)),
            const NovelIcon(
              NovelIconKind.southRounded,
              size: 16,
              color: Color(0xFFEF4444),
            ),
            Container(width: 2, height: 8, color: const Color(0xFFEF4444)),
          ],
        ),
      );
    }

    return SizedBox(
      width: 72,
      child: Row(
        children: [
          Expanded(child: Container(height: 1.8, color: const Color(0xFFEF4444))),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFF7F1D1D),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFEF4444)),
            ),
            child: const NovelIcon(
              NovelIconKind.arrowForwardRounded,
              size: 13,
              color: Colors.white,
            ),
          ),
          Expanded(child: Container(height: 1.8, color: const Color(0xFFEF4444))),
        ],
      ),
    );
  }
}

class _InvestigationGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFF1E293B).withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    const step = 28.0;

    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _RedThreadPainter extends CustomPainter {
  _RedThreadPainter({
    required this.connections,
    required this.nodePositions,
    required this.selectedCharacterId,
    required this.selectedRelationshipId,
  });

  final List<NovelCharacterRelationship> connections;
  final Map<String, Offset> nodePositions;
  final String? selectedCharacterId;
  final String? selectedRelationshipId;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < connections.length; i++) {
      final rel = connections[i];
      final start = nodePositions[rel.sourceCharacterId];
      final end = nodePositions[rel.targetCharacterId];
      if (start == null || end == null) continue;

      final isCharFocus =
          selectedCharacterId != null &&
          (rel.sourceCharacterId == selectedCharacterId ||
              rel.targetCharacterId == selectedCharacterId);
      final isRelFocus = selectedRelationshipId == rel.id;
      final isDimmed =
          (selectedCharacterId != null && !isCharFocus) ||
          (selectedRelationshipId != null && !isRelFocus);

      final color = isRelFocus
          ? const Color(0xFFFBBF24)
          : isDimmed
          ? const Color(0xFFEF4444).withValues(alpha: 0.16)
          : const Color(0xFFEF4444).withValues(alpha: 0.82);

      final paint = Paint()
        ..color = color
        ..strokeWidth = isRelFocus ? 2.6 : (isCharFocus ? 2.1 : 1.5)
        ..style = PaintingStyle.stroke;

      // Slight curve so bidirectional or overlapping threads remain distinct.
      final mid = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
      final dx = end.dx - start.dx;
      final dy = end.dy - start.dy;
      final len = math.max(1.0, math.sqrt(dx * dx + dy * dy));
      final normal = Offset(-dy / len, dx / len);
      final curveOffset = (i.isEven ? 28.0 : -28.0);
      final control = mid + normal * curveOffset;

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);

      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RedThreadPainter oldDelegate) =>
      oldDelegate.connections != connections ||
      oldDelegate.nodePositions != nodePositions ||
      oldDelegate.selectedCharacterId != selectedCharacterId ||
      oldDelegate.selectedRelationshipId != selectedRelationshipId;
}

class _LandscapeInvestigationNetworkScreen extends StatefulWidget {
  const _LandscapeInvestigationNetworkScreen({
    required this.characters,
    required this.connections,
    required this.charactersById,
    this.initialSelectedCharacterId,
    this.initialSelectedRelationshipId,
  });

  final List<NovelCharacter> characters;
  final List<NovelCharacterRelationship> connections;
  final Map<String, NovelCharacter> charactersById;
  final String? initialSelectedCharacterId;
  final String? initialSelectedRelationshipId;

  @override
  State<_LandscapeInvestigationNetworkScreen> createState() =>
      _LandscapeInvestigationNetworkScreenState();
}

class _LandscapeInvestigationNetworkScreenState
    extends State<_LandscapeInvestigationNetworkScreen> {
  String? _selectedCharacterId;
  String? _selectedRelationshipId;

  @override
  void initState() {
    super.initState();
    _selectedCharacterId = widget.initialSelectedCharacterId;
    _selectedRelationshipId = widget.initialSelectedRelationshipId;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  void _close() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    Navigator.of(context).pop();
  }

  void _toggleCharacter(String id) {
    setState(() {
      _selectedCharacterId = _selectedCharacterId == id ? null : id;
      _selectedRelationshipId = null;
    });
  }

  void _toggleRelationship(String id) {
    setState(() {
      _selectedRelationshipId = _selectedRelationshipId == id ? null : id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeRel = _selectedRelationshipId == null
        ? null
        : widget.connections.cast<NovelCharacterRelationship?>().firstWhere(
            (r) => r?.id == _selectedRelationshipId,
            orElse: () => null,
          );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF070B14),
        body: SafeArea(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F172A),
                  border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
                ),
                child: Row(
                  children: [
                    const NovelIcon(
                      NovelIconKind.accountTreeRounded,
                      color: Color(0xFFF87171),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'شبكة خيوط التحقيق',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFF8FAFC),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: SizedBox(
                        height: 32,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            _BoardFilterPill(
                              label: 'الكل',
                              selected: _selectedCharacterId == null,
                              onTap: () => setState(() {
                                _selectedCharacterId = null;
                                _selectedRelationshipId = null;
                              }),
                            ),
                            const SizedBox(width: 6),
                            for (final c in widget.characters) ...[
                              _BoardFilterPill(
                                label: c.name,
                                selected: _selectedCharacterId == c.id,
                                onTap: () => _toggleCharacter(c.id),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Material(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: _close,
                        borderRadius: BorderRadius.circular(10),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              NovelIcon(
                                NovelIconKind.closeRounded,
                                size: 16,
                                color: Color(0xFFF8FAFC),
                              ),
                              SizedBox(width: 4),
                              Text(
                                'إغلاق',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFF8FAFC),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final count = widget.characters.length;
                    final canvasWidth = math.max(
                      constraints.maxWidth,
                      count * 165.0,
                    );
                    final canvasHeight = math.max(
                      constraints.maxHeight,
                      math.max(360.0, count * 68.0),
                    );
                    final center = Offset(canvasWidth / 2, canvasHeight / 2);
                    final radiusX = math.max(165.0, canvasWidth * 0.38);
                    final radiusY = math.max(120.0, canvasHeight * 0.35);

                    final nodePositions = <String, Offset>{};
                    for (var i = 0; i < count; i++) {
                      final angle = count == 1
                          ? -math.pi / 2
                          : (-math.pi / 2) + (2 * math.pi * i / count);
                      nodePositions[widget.characters[i].id] = Offset(
                        center.dx + radiusX * math.cos(angle),
                        center.dy + radiusY * math.sin(angle),
                      );
                    }

                    return InteractiveViewer(
                      constrained: false,
                      boundaryMargin: const EdgeInsets.all(60),
                      minScale: 0.65,
                      maxScale: 2.5,
                      child: SizedBox(
                        width: canvasWidth,
                        height: canvasHeight,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _InvestigationGridPainter(),
                              ),
                            ),
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _RedThreadPainter(
                                  connections: widget.connections,
                                  nodePositions: nodePositions,
                                  selectedCharacterId: _selectedCharacterId,
                                  selectedRelationshipId:
                                      _selectedRelationshipId,
                                ),
                              ),
                            ),
                            for (var i = 0; i < widget.connections.length; i++)
                              _buildThreadLabel(
                                i: i,
                                rel: widget.connections[i],
                                nodePositions: nodePositions,
                              ),
                            for (var i = 0; i < count; i++)
                              _buildLandscapeNode(
                                character: widget.characters[i],
                                position:
                                    nodePositions[widget.characters[i].id]!,
                                tilt: i.isEven ? -0.02 : 0.02,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (activeRel != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0F172A),
                    border: Border(top: BorderSide(color: Color(0xFF1E293B))),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFBBF24).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${widget.charactersById[activeRel.sourceCharacterId]?.name ?? ''} -> ${widget.charactersById[activeRel.targetCharacterId]?.name ?? ''}',
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFFCD34D),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          activeRel.impactSummary.isNotEmpty
                              ? '${activeRel.relationshipLabel}: ${activeRel.impactSummary}'
                              : activeRel.relationshipLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11.5,
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThreadLabel({
    required int i,
    required NovelCharacterRelationship rel,
    required Map<String, Offset> nodePositions,
  }) {
    final isCharFocus =
        _selectedCharacterId != null &&
        (rel.sourceCharacterId == _selectedCharacterId ||
            rel.targetCharacterId == _selectedCharacterId);
    final isRelFocus = _selectedRelationshipId == rel.id;
    final showAllLabels = widget.connections.length <= 6 &&
        _selectedCharacterId == null &&
        _selectedRelationshipId == null;
    if (!showAllLabels && !isCharFocus && !isRelFocus) {
      return const SizedBox.shrink();
    }

    final start = nodePositions[rel.sourceCharacterId];
    final end = nodePositions[rel.targetCharacterId];
    if (start == null || end == null) return const SizedBox.shrink();

    final mid = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final len = math.max(1.0, math.sqrt(dx * dx + dy * dy));
    final normal = Offset(-dy / len, dx / len);
    final curveOffset = (i.isEven ? 28.0 : -28.0);
    final control = mid + normal * curveOffset;
    // Exact quadratic Bezier midpoint at t = 0.5: 0.25*start + 0.5*control + 0.25*end.
    final labelCenter = Offset(
      0.25 * start.dx + 0.5 * control.dx + 0.25 * end.dx,
      0.25 * start.dy + 0.5 * control.dy + 0.25 * end.dy,
    );

    return Positioned(
      left: labelCenter.dx - 55,
      top: labelCenter.dy - 12,
      child: GestureDetector(
        onTap: () => _toggleRelationship(rel.id),
        child: Container(
          width: 110,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: isRelFocus
                ? const Color(0xFF78350F)
                : const Color(0xFF0B1120).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isRelFocus
                  ? const Color(0xFFFBBF24)
                  : const Color(0xFFEF4444).withValues(alpha: 0.65),
            ),
          ),
          child: Text(
            rel.relationshipLabel,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: isRelFocus
                  ? const Color(0xFFFEF3C7)
                  : const Color(0xFFFCA5A5),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLandscapeNode({
    required NovelCharacter character,
    required Offset position,
    required double tilt,
  }) {
    final isSelected = _selectedCharacterId == character.id;
    final isRelated =
        _selectedCharacterId == null ||
        isSelected ||
        widget.connections.any(
          (r) =>
              (r.sourceCharacterId == _selectedCharacterId &&
                  r.targetCharacterId == character.id) ||
              (r.targetCharacterId == _selectedCharacterId &&
                  r.sourceCharacterId == character.id),
        );

    const cardWidth = 122.0;
    const cardHeight = 52.0;

    return Positioned(
      left: position.dx - (cardWidth / 2),
      top: position.dy - (cardHeight / 2),
      child: Transform.rotate(
        angle: tilt,
        child: GestureDetector(
          onTap: () => _toggleCharacter(character.id),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: isRelated ? 1.0 : 0.3,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.topCenter,
              children: [
                Container(
                  width: cardWidth,
                  constraints: const BoxConstraints(minHeight: cardHeight),
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 7),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF7F1D1D)
                        : const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFFF87171)
                          : const Color(0xFF475569),
                      width: isSelected ? 1.6 : 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isSelected
                            ? const Color(0x66EF4444)
                            : const Color(0x55000000),
                        blurRadius: isSelected ? 12 : 7,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        character.name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFF8FAFC),
                        ),
                      ),
                      if (character.originalName?.isNotEmpty ?? false)
                        Text(
                          character.originalName!,
                          textDirection: TextDirection.ltr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 9.5,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  top: -5,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFFEF4444),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF070B14),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
