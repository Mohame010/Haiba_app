import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/helpers/app_logger.dart';

enum KashierPaymentMethod { card, wallet }

class KashierPaymentResponse {
  final bool isSuccess;
  final String? sessionId;
  final String? attemptId;
  final String? paymentUrl;
  final String? message;

  const KashierPaymentResponse({
    required this.isSuccess,
    this.sessionId,
    this.attemptId,
    this.paymentUrl,
    this.message,
  });
}

class KashierPaymentService {
  /// Creates a hosted Kashier payment session through a Supabase Edge Function.
  /// Kashier credentials must never be bundled in the Flutter application.
  static Future<KashierPaymentResponse> createPaymentSession({
    required String lectureId,
    required String lectureTitle,
    required double amount,
    required String studentName,
    required String studentPhone,
    required KashierPaymentMethod paymentMethod,
    String itemLabel = 'حصة',
    String? offerId,
    String? itemType,
    String? itemId,
  }) async {
    AppLogger.authLog(
      '[KASHIER] Requesting payment session for: $lectureTitle',
      data: {
        'amount': amount,
        'studentPhone': AppLogger.maskedPhone(studentPhone),
        'method': paymentMethod.name,
      },
    );

    try {
      final response = await Supabase.instance.client.functions.invoke(
        'fawaterak-create-invoice',
        body: {
          if (offerId != null) 'offer_id': offerId,
          if (offerId == null) 'item_type': itemType ?? 'lecture',
          if (offerId == null) 'item_id': itemId ?? lectureId,
          'amount': amount,
          'student_name': studentName,
          'student_phone': studentPhone,
          'payment_method': paymentMethod.name,
          'item_label': itemLabel,
        },
      );
      final data = response.data;
      AppLogger.authLog(
        '[KASHIER] Payment session response',
        data: {'httpStatus': response.status, 'body': data},
      );
      if (response.status >= 200 &&
          response.status < 300 &&
          data is Map &&
          data['success'] == true) {
        return KashierPaymentResponse(
          isSuccess: true,
          sessionId: data['invoice_id']?.toString(),
          attemptId: data['attempt_id']?.toString(),
          paymentUrl: data['payment_url']?.toString(),
          message: 'تم إنشاء جلسة الدفع عبر كاشير',
        );
      }
      final message = data is Map
          ? (data['details'] ?? data['error'])?.toString()
          : data?.toString();
      throw StateError(message ?? 'تعذر إنشاء جلسة الدفع عبر كاشير');
    } catch (error, stackTrace) {
      AppLogger.authLog(
        '[KASHIER] Payment session request failed',
        error: error,
        stackTrace: stackTrace,
      );
      return KashierPaymentResponse(
        isSuccess: false,
        message: error.toString(),
      );
    }
  }
}
