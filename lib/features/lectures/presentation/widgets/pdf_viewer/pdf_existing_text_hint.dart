import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';

/// A short, self-explanatory guide shown when the PDF already has selectable text.
class PdfExistingTextHint extends StatefulWidget {
  const PdfExistingTextHint({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  State<PdfExistingTextHint> createState() => _PdfExistingTextHintState();
}

class _PdfExistingTextHintState extends State<PdfExistingTextHint>
    with SingleTickerProviderStateMixin {
  late final AnimationController _demo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _demo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutCubic,
    builder: (context, value, child) => Opacity(
      opacity: value,
      child: Transform.translate(
        // Enter from below, then settle into the floating card position.
        offset: Offset(0, 32 * (1 - value)),
        child: child,
      ),
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Material(
          color: Colors.white,
          elevation: 14,
          shadowColor: const Color(0x330F172A),
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(
                        Icons.text_fields_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'النص موجود بالفعل في الصفحة',
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF172033),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'إغلاق الإرشاد',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close_rounded, size: 19),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'اضغط مطولًا لتحديد كلمة أو جملة، ثم اضغط «ترجمة المحدد».',
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 12.5,
                    height: 1.5,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 12),
                AnimatedBuilder(
                  animation: _demo,
                  builder: (context, _) {
                    final progress = Curves.easeInOut.transform(_demo.value);
                    return Row(
                      children: [
                        const Icon(
                          Icons.touch_app_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 6),
                        const Text('حدد ', style: TextStyle(fontFamily: 'IBM')),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(
                              alpha: .10 + .28 * progress,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'الكلمة أو الجملة',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.arrow_back_rounded,
                          size: 16,
                          color: AppColors.primary.withValues(alpha: progress),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Opacity(
                            opacity: progress,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'ترجمة',
                                style: TextStyle(
                                  fontFamily: 'IBM',
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
