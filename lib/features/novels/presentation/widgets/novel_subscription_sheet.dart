import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'novel_icons.dart';

import '../../../../core/services/feature_quota_service.dart';
import '../../../../core/services/payment_settings_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../lectures/data/services/kashier_payment_service.dart';
import '../../../lectures/presentation/screens/offer_payment_screen.dart';
import '../../data/novels_repository.dart';
import '../../domain/novel_entities.dart';

enum _SubscriptionPaymentOption {
  wallet('محافظ إلكترونية', Icons.account_balance_wallet_rounded, KashierPaymentMethod.wallet),
  visaCard('كارت فيزا / ماستركارد', Icons.credit_card_rounded, KashierPaymentMethod.card);

  const _SubscriptionPaymentOption(this.label, this.icon, this.method);
  final String label;
  final IconData icon;
  final KashierPaymentMethod method;
}

class NovelSubscriptionSheet extends StatefulWidget {
  const NovelSubscriptionSheet({super.key, this.message});

  final String? message;

  static Future<bool?> show(BuildContext context, {String? message}) async {
    await PaymentSettingsService.instance.ensureLoaded();
    if (!PaymentSettingsService.instance.isEnabled || !context.mounted) {
      return null;
    }
    return showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        ),
        builder: (sheetContext) => Theme(
          data: Theme.of(sheetContext).copyWith(
            canvasColor: Colors.white,
            scaffoldBackgroundColor: Colors.white,
            colorScheme: Theme.of(sheetContext).colorScheme.copyWith(
              surface: Colors.white,
              onSurface: const Color(0xff17202A),
            ),
          ),
          child: NovelSubscriptionSheet(message: message),
        ),
      );
  }

  @override
  State<NovelSubscriptionSheet> createState() => _NovelSubscriptionSheetState();
}

class _NovelSubscriptionSheetState extends State<NovelSubscriptionSheet> {
  final _repository = NovelsRepository();
  final _couponController = TextEditingController();
  late Future<List<NovelSubscriptionPlan>> _plans;
  String? _error;
  String? _payingPlanId;
  bool _redeemingCoupon = false;
  String? _couponMessage;
  bool _couponSuccess = false;

  @override
  void initState() {
    super.initState();
    _plans = _loadNormalizedPlans();
    FeatureQuotaService.instance.ensureInitialized();
  }

  @override
  void dispose() {
    _couponController.dispose();
    super.dispose();
  }

  Future<List<NovelSubscriptionPlan>> _loadNormalizedPlans() async {
    List<NovelSubscriptionPlan> remote = const [];
    try {
      remote = await _repository.fetchSubscriptionPlans();
    } catch (_) {
      // Fallback to curated local plan definitions when offline.
    }

    NovelSubscriptionPlan? findByDuration(int targetDays) {
      for (final p in remote) {
        if ((p.durationDays - targetDays).abs() <= 5) return p;
      }
      return null;
    }

    final remoteMonthly = findByDuration(30);
    final remoteThreeMonths = findByDuration(90);

    final monthlyPlan = NovelSubscriptionPlan(
      id: remoteMonthly?.id ?? '00000000-0000-4000-8000-000000000070',
      name: 'الباقة الشهرية',
      durationDays: 30,
      price: 70,
      oldPrice: 100,
      isDiscount: true,
      discountLabel: 'خصم 30 جنيه',
      currency: 'EGP',
      listeningLimitSeconds: 72000, // 20 hours/month (less than 3-month unlimited)
      listeningPeriod: 'month',
      openAllNovels: true,
      openPoetry: true,
      openPodcasts: true,
      unlimitedExams: true,
      description: 'تفتح جميع المزايا لمدة شهر مع ساعات استماع شهرية محددة.',
    );

    final threeMonthsPlan = NovelSubscriptionPlan(
      id: remoteThreeMonths?.id ?? '00000000-0000-4000-8000-000000000130',
      name: 'باقة 3 شهور (بلا حدود)',
      durationDays: 90,
      price: 130,
      isDiscount: true,
      discountLabel: 'الأوفر • بلا حدود',
      currency: 'EGP',
      listeningLimitSeconds: null,
      listeningPeriod: 'unlimited',
      openAllNovels: true,
      openPoetry: true,
      openPodcasts: true,
      unlimitedExams: true,
      description: 'فتح كامل وبلا حدود لجميع المزايا وساعات الاستماع لمدة 3 شهور.',
    );

    return [threeMonthsPlan, monthlyPlan];
  }

  Future<void> _redeemCoupon() async {
    if (_redeemingCoupon) return;
    setState(() {
      _redeemingCoupon = true;
      _couponMessage = null;
    });
    final res = await FeatureQuotaService.instance.redeemCoupon(
      _couponController.text,
    );
    if (!mounted) return;
    setState(() {
      _redeemingCoupon = false;
      _couponSuccess = res.success;
      _couponMessage = res.message;
    });
    if (res.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  Future<void> _buy(NovelSubscriptionPlan plan) async {
    if (_payingPlanId != null) return;
    setState(() {
      _payingPlanId = plan.id;
      _error = null;
    });
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) throw StateError('سجّل الدخول قبل شراء الاشتراك.');
      final metadata = user.userMetadata ?? const <String, dynamic>{};
      final response = await KashierPaymentService.createPaymentSession(
        lectureId: plan.id,
        lectureTitle: 'اشتراك Q360 - ${plan.name}',
        amount: plan.price,
        studentName: metadata['name'] as String? ?? 'طالب Q360',
        studentPhone: metadata['phone'] as String? ?? user.phone ?? '',
        paymentMethod: KashierPaymentMethod.card,
        itemLabel: 'اشتراك المزايا الكاملة',
        itemType: 'novel_subscription',
        itemId: plan.id,
      );
      if (!response.isSuccess) {
        throw StateError(response.message ?? 'تعذر إنشاء جلسة الدفع.');
      }
      final url = response.paymentUrl;
      final attemptId = response.attemptId;
      if (url == null ||
          url.isEmpty ||
          attemptId == null ||
          attemptId.isEmpty) {
        throw StateError('لم تُرجع خدمة الدفع بيانات جلسة مكتملة.');
      }
      if (!mounted) return;
      final paid = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => OfferPaymentScreen(
            paymentUrl: url,
            attemptId: attemptId,
            title: 'اشتراك Q360 - ${plan.name}',
          ),
        ),
      );
      if (!mounted) return;
      if (paid == true) {
        Navigator.of(context).pop(true);
        return;
      }
      final activeNow = await _repository
          .hasActiveSubscription()
          .catchError((_) => false);
      if (activeNow && mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      final msg = error.toString();
      if (mounted) {
        setState(
          () => _error = msg.contains('novel_subscription_plan_unavailable')
              ? 'هذه الباقة غير مفعلة حاليًا على الخادم. تأكد من إضافة الباقة في جدول novel_subscription_plans على Supabase.'
              : 'تعذر بدء الدفع: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _payingPlanId = null);
    }
  }

  void _retry() {
    setState(() {
      _error = null;
      _plans = _loadNormalizedPlans();
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screenHeight * .92),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16.w,
            6.h,
            16.w,
            MediaQuery.viewInsetsOf(context).bottom + 16.h,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 50.w,
                  height: 50.w,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFF59E0B).withAlpha(40),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const NovelIcon(
                    NovelIconKind.workspacePremiumRounded,
                    color: Color(0xFFD97706),
                    size: 28,
                  ),
                ),
              ),
              SizedBox(height: 10.h),
              Text(
                'باقات الاشتراك والمزايا الكاملة',
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'IBM',
                  color: AppColors.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 4.h),
              Text(
                widget.message ??
                    'افتح جميع الروايات والشعر وامتحانات الشعر والبودكاست والاستماع في الخلفية والنافذة المنبثقة والترجمة والذكاء الاصطناعي.',
                style: TextStyle(
                  fontSize: 12.sp,
                  color: AppColors.textSecondary,
                  fontFamily: 'IBM',
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 12.h),

              // 7-day free coupon box
              Container(
                padding: EdgeInsets.all(10.w),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(14.r),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.confirmation_number_outlined,
                          size: 16,
                          color: Color(0xFF047857),
                        ),
                        SizedBox(width: 6.w),
                        Text(
                          'كوبون تجربة 7 أيام مجانًا للجميع (مثال: FREE7)',
                          style: TextStyle(
                            fontFamily: 'IBM',
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF065F46),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 8.h),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _couponController,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                              hintText: 'أدخل كود الكوبون',
                              hintStyle: TextStyle(
                                fontFamily: 'IBM',
                                fontSize: 12.sp,
                                color: const Color(0xFF94A3B8),
                              ),
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10.w,
                                vertical: 9.h,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10.r),
                                borderSide: const BorderSide(
                                  color: Color(0xFFCBD5E1),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 8.w),
                        FilledButton(
                          onPressed: _redeemingCoupon ? null : _redeemCoupon,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            padding: EdgeInsets.symmetric(
                              horizontal: 14.w,
                              vertical: 10.h,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10.r),
                            ),
                          ),
                          child: _redeemingCoupon
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  'تفعيل',
                                  style: TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 12.sp,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    if (_couponMessage != null) ...[
                      SizedBox(height: 6.h),
                      Text(
                        _couponMessage!,
                        style: TextStyle(
                          fontFamily: 'IBM',
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                          color: _couponSuccess
                              ? const Color(0xFF047857)
                              : AppColors.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(height: 10.h),

              // Available payment methods info (non-selectable informational badges)
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 8.h),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12.r),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'طرق الدفع المتاحة:',
                      style: TextStyle(
                        fontFamily: 'IBM',
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    SizedBox(height: 6.h),
                    Wrap(
                      spacing: 6.w,
                      runSpacing: 6.h,
                      children: [
                        for (final opt in _SubscriptionPaymentOption.values)
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 8.w,
                              vertical: 5.h,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8.r),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  opt.icon,
                                  size: 14,
                                  color: AppColors.primary,
                                ),
                                SizedBox(width: 4.w),
                                Text(
                                  opt.label,
                                  style: TextStyle(
                                    fontFamily: 'IBM',
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF334155),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(height: 12.h),

              if (_error != null) ...[
                Container(
                  padding: EdgeInsets.all(10.w),
                  decoration: BoxDecoration(
                    color: AppColors.error.withAlpha(15),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: AppColors.error,
                      fontSize: 11.5.sp,
                      fontFamily: 'IBM',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                SizedBox(height: 8.h),
                TextButton(
                  onPressed: _retry,
                  child: const Text('إعادة المحاولة'),
                ),
              ],
              Flexible(
                child: FutureBuilder<List<NovelSubscriptionPlan>>(
                  future: _plans,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    final plans = snapshot.data ?? const [];
                    return ListView.separated(
                      shrinkWrap: true,
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.only(bottom: 12.h),
                      itemCount: plans.length,
                      separatorBuilder: (_, _) => SizedBox(height: 12.h),
                      itemBuilder: (context, index) =>
                          _buildPlanCard(plans[index]),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlanCard(NovelSubscriptionPlan plan) {
    final paying = _payingPlanId == plan.id;
    final isThreeMonths = plan.durationDays >= 85;
    final currencyLabel = plan.currency == 'EGP' ? 'جنيه' : plan.currency;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18.r),
      child: InkWell(
        borderRadius: BorderRadius.circular(18.r),
        onTap: _payingPlanId == null ? () => _buy(plan) : null,
        child: Container(
          padding: EdgeInsets.all(15.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: isThreeMonths
                  ? const Color(0xFFF59E0B).withAlpha(160)
                  : AppColors.primary.withAlpha(80),
              width: isThreeMonths ? 1.6 : 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color:
                    (isThreeMonths
                            ? const Color(0xFFF59E0B)
                            : AppColors.primary)
                        .withAlpha(14),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (plan.hasDiscount) ...[
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 4.h,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isThreeMonths
                              ? const [Color(0xFFF59E0B), Color(0xFFD97706)]
                              : const [AppColors.primary, AppColors.primaryDark],
                        ),
                        borderRadius: BorderRadius.circular(20.r),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.local_offer_rounded,
                            size: 12.sp,
                            color: Colors.white,
                          ),
                          SizedBox(width: 4.w),
                          Text(
                            plan.discountLabel ?? 'عرض خاص',
                            style: TextStyle(
                              fontFamily: 'IBM',
                              fontSize: 10.5.sp,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10.h),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42.w,
                    height: 42.w,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withAlpha(16),
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                    child: const NovelIcon(
                      NovelIconKind.autoStoriesRounded,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          plan.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15.sp,
                            fontFamily: 'IBM',
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2.h),
                        Text(
                          _durationLabel(plan.durationDays),
                          style: TextStyle(
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                            fontFamily: 'IBM',
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 8.w),
                  paying
                      ? SizedBox(
                          width: 24.w,
                          height: 24.w,
                          child: const CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 7.h,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (plan.hasDiscount &&
                                  plan.oldPrice != null &&
                                  plan.oldPrice! > plan.price)
                                Text(
                                  '${plan.oldPrice!.toStringAsFixed(0)} $currencyLabel',
                                  style: TextStyle(
                                    decoration: TextDecoration.lineThrough,
                                    fontSize: 10.sp,
                                    color: Colors.white70,
                                    fontFamily: 'IBM',
                                  ),
                                ),
                              Text(
                                '${plan.price.toStringAsFixed(0)} $currencyLabel',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.sp,
                                  color: Colors.white,
                                  fontFamily: 'IBM',
                                ),
                              ),
                            ],
                          ),
                        ),
                ],
              ),
              SizedBox(height: 12.h),
              _buildFeatureRow(
                icon: Icons.menu_book_rounded,
                text: 'فتح جميع الروايات والشعر والقصص',
              ),
              SizedBox(height: 5.h),
              _buildFeatureRow(
                icon: Icons.quiz_rounded,
                text: 'حل امتحانات على الشعر والبودكاست والروايات',
              ),
              SizedBox(height: 5.h),
              _buildFeatureRow(
                icon: Icons.picture_in_picture_alt_rounded,
                text: 'الاستماع في الخلفية وفي نافذة منبثقة',
              ),
              SizedBox(height: 5.h),
              _buildFeatureRow(
                icon: Icons.document_scanner_rounded,
                text: 'الترجمة والتلخيص واستخراج النص من الصور وملفات PDF بلا حدود',
              ),
              SizedBox(height: 5.h),
              _buildFeatureRow(
                icon: Icons.headphones_rounded,
                text: plan.listeningLimitSeconds == null ||
                        plan.listeningPeriod == 'unlimited'
                    ? 'ساعات استماع بلا حدود'
                    : '${(plan.listeningLimitSeconds! / 3600).round()} ساعة استماع شهريًا',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureRow({required IconData icon, required String text}) {
    return Row(
      children: [
        Icon(icon, size: 15.sp, color: AppColors.primary),
        SizedBox(width: 7.w),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontFamily: 'IBM',
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  String _durationLabel(int days) => switch (days) {
    30 => 'اشتراك شهري (30 يومًا)',
    90 => 'اشتراك 3 شهور (90 يومًا)',
    _ => '$days يومًا',
  };
}
