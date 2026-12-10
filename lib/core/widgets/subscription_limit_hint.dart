import 'package:material_ui/material_ui.dart';

import '../../features/core/theme/app_colors.dart';
import '../../features/novels/presentation/widgets/novel_subscription_sheet.dart';
import '../services/feature_quota_service.dart';
import '../services/payment_settings_service.dart';

/// Displays a subtle subscription hint above limited widgets, and highlights
/// clearly when the free monthly/feature limit is exhausted.
class SubscriptionLimitHint extends StatelessWidget {
  const SubscriptionLimitHint({
    super.key,
    required this.snapshot,
    this.onSubscribed,
    this.compact = false,
  });

  final FeatureQuotaSnapshot? snapshot;
  final VoidCallback? onSubscribed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PaymentSettingsService.instance.enabled,
      builder: (context, paymentsEnabled, _) {
        if (!paymentsEnabled) return const SizedBox.shrink();
        return _buildHint(context);
      },
    );
  }

  Widget _buildHint(BuildContext context) {
    final s = snapshot;
    if (s == null || s.hasSubscription) return const SizedBox.shrink();

    final exhausted = s.isExhausted;
    final bgColor = exhausted
        ? const Color(0xFFFEF3C7)
        : AppColors.primary.withValues(alpha: 0.06);
    final borderColor = exhausted
        ? const Color(0xFFF59E0B)
        : AppColors.primary.withValues(alpha: 0.18);
    final textColor = exhausted
        ? const Color(0xFF92400E)
        : const Color(0xFF475569);
    final accentColor = exhausted ? const Color(0xFFD97706) : AppColors.primary;

    final message = exhausted
        ? 'انتهت الحصة المجانية (${s.used}/${s.limit}). اشترك الآن لفتح بلا حدود'
        : 'المتبقي مجانًا: ${s.remaining}/${s.limit} • متاح اشتراك بلا حدود';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          final subscribed = await NovelSubscriptionSheet.show(
            context,
            message: exhausted
                ? 'انتهى الحد المجاني لميزة ${s.feature.label}. اختر باقتك أو استخدم كوبون الـ 7 أيام المجانية.'
                : 'اشترك لفتح ${s.feature.label} وجميع المزايا بلا حدود.',
          );
          if (subscribed == true) {
            onSubscribed?.call();
          }
        },
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: compact ? 5 : 7,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor, width: exhausted ? 1.3 : 1),
          ),
          child: Row(
            children: [
              Icon(
                exhausted
                    ? Icons.workspace_premium_rounded
                    : Icons.auto_awesome_outlined,
                size: compact ? 14 : 16,
                color: accentColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontFamily: 'IBM',
                    fontSize: compact ? 10.5 : 11.5,
                    fontWeight: exhausted ? FontWeight.w800 : FontWeight.w600,
                    color: textColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  exhausted ? 'اشترك الآن' : 'ترقية',
                  style: const TextStyle(
                    fontFamily: 'IBM',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
