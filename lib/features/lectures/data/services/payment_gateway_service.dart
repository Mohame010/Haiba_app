import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/helpers/app_logger.dart';

enum PaymentMethod { card, wallet }

class PaymentSessionResponse {
  final bool isSuccess;
  final String? sessionId;
  final String? attemptId;
  final String? paymentUrl;
  final String? message;
  final String? provider;

  const PaymentSessionResponse({
    required this.isSuccess,
    this.sessionId,
    this.attemptId,
    this.paymentUrl,
    this.message,
    this.provider,
  });
}

class PaymentGatewayService {
  /// The Edge Function chooses the gateway from Supabase settings.
  static Future<PaymentSessionResponse> createPaymentSession({
    required String lectureId,
    required String lectureTitle,
    required double amount,
    required String studentName,
    required String studentPhone,
    required PaymentMethod paymentMethod,
    String itemLabel = 'حصة',
    String? offerId,
    String? itemType,
    String? itemId,
  }) async {
    AppLogger.authLog(
      '[PAYMENT] Requesting payment session for: $lectureTitle',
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
        '[PAYMENT] Payment session response',
        data: {
          'httpStatus': response.status,
          'provider': data is Map ? data['provider'] : null,
        },
      );
      if (response.status >= 200 &&
          response.status < 300 &&
          data is Map &&
          data['success'] == true) {
        return PaymentSessionResponse(
          isSuccess: true,
          sessionId: data['invoice_id']?.toString(),
          attemptId: data['attempt_id']?.toString(),
          paymentUrl: data['payment_url']?.toString(),
          provider: data['provider']?.toString(),
          message: 'تم إنشاء جلسة الدفع',
        );
      }
      final message = data is Map
          ? (data['details'] ?? data['error'])?.toString()
          : data?.toString();
      throw StateError(message ?? 'تعذر إنشاء جلسة الدفع');
    } catch (error, stackTrace) {
      AppLogger.authLog(
        '[PAYMENT] Payment session request failed',
        error: error,
        stackTrace: stackTrace,
      );
      return PaymentSessionResponse(
        isSuccess: false,
        message: error.toString(),
      );
    }
  }
}
