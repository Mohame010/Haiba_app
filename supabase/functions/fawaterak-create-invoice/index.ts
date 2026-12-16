import { serve } from 'https://deno.land/std@0.177.0/http/server.ts';
import { createClient } from 'npm:@supabase/supabase-js@2.117.2';
import {
  corsHeaders,
  getKashierConfig,
} from '../_shared/kashier_config.ts';
import { getFawaterakConfig } from '../_shared/fawaterak_config.ts';
import { getActivePaymentGateway } from '../_shared/payment_gateway.ts';
import { getPayableSubscriptionPrice } from '../_shared/subscription_price.ts';

const jsonResponse = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  const traceId = crypto.randomUUID();
  const log = (event: string, details: Record<string, unknown> = {}) =>
    console.log(JSON.stringify({
      service: 'create-payment-session',
      event,
      trace_id: traceId,
      ...details,
    }));

  try {
    const authHeader = req.headers.get('Authorization');
    if (!authHeader?.startsWith('Bearer ')) {
      return jsonResponse({ error: 'unauthorized', trace_id: traceId }, 401);
    }
    const supabaseUrl = Deno.env.get('SUPABASE_URL');
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!supabaseUrl || !serviceRoleKey) {
      return jsonResponse({ error: 'server_configuration_error', trace_id: traceId }, 500);
    }
    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false },
    });
    const token = authHeader.replace('Bearer ', '').trim();
    const { data: { user }, error: authError } = await admin.auth.getUser(token);
    if (authError || !user) {
      return jsonResponse({ error: 'unauthorized', trace_id: traceId }, 401);
    }
    const provider = await getActivePaymentGateway(admin);
    const kashierConfig = provider === 'kashier' ? getKashierConfig() : null;
    const fawaterakConfig = provider === 'fawaterak' ? getFawaterakConfig() : null;
    if (kashierConfig &&
      (!kashierConfig.apiKey || !kashierConfig.secretKey || !kashierConfig.merchantId)) {
      return jsonResponse({ error: 'kashier_configuration_missing', trace_id: traceId }, 500);
    }
    if (fawaterakConfig && !fawaterakConfig.apiKey) {
      return jsonResponse({ error: 'fawaterak_configuration_missing', trace_id: traceId }, 500);
    }

    const body = await req.json().catch(() => ({}));
    const paymentMethod = body.payment_method === 'wallet' ? 'wallet' :
      body.payment_method === 'card' ? 'card' : null;
    if (!paymentMethod) {
      return jsonResponse({ error: 'invalid_payment_method', trace_id: traceId }, 400);
    }
    const offerId = typeof body.offer_id === 'string' ? body.offer_id : null;
    const itemType = typeof body.item_type === 'string'
      ? body.item_type.trim().toLowerCase()
      : null;
    const itemId = typeof body.item_id === 'string' ? body.item_id : null;
    const requestedAmount = Number(body.amount);
    let amount = 0;
    let title = '';

    if (offerId) {
      const { data: offer, error } = await admin
        .from('commerce_offers')
        .select('id, title, offer_price, is_active, starts_at, ends_at')
        .eq('id', offerId)
        .single();
      const now = Date.now();
      if (
        error || !offer || !offer.is_active ||
        (offer.starts_at && new Date(offer.starts_at).getTime() > now) ||
        (offer.ends_at && new Date(offer.ends_at).getTime() <= now)
      ) {
        return jsonResponse({ error: 'offer_not_available', trace_id: traceId }, 400);
      }
      amount = Number(offer.offer_price);
      title = offer.title;
    } else if (itemType === 'lecture' && itemId) {
      const { data: lecture, error } = await admin
        .from('lectures')
        .select('id, title, online_price, price, center_price, is_published')
        .eq('id', itemId)
        .single();
      if (error || !lecture?.is_published) {
        return jsonResponse({ error: 'lecture_not_available', trace_id: traceId }, 400);
      }
      const regularPrice = Number(lecture.online_price ?? lecture.price);
      const centerPrice = Number(lecture.center_price);
      const { data: attendance } = await admin
        .from('group_attendance')
        .select('lecture_id')
        .eq('student_id', user.id)
        .eq('lecture_id', itemId)
        .maybeSingle();
      const canUseCenterPrice = attendance != null && centerPrice > 0;
      amount = canUseCenterPrice &&
          Math.abs(requestedAmount - centerPrice) <= 0.01
        ? centerPrice
        : regularPrice;
      title = lecture.title;
    } else if (itemType === 'course' && itemId) {
      const { data: course, error } = await admin
        .from('courses')
        .select('id, title, price, is_published')
        .eq('id', itemId)
        .single();
      if (error || !course?.is_published) {
        return jsonResponse({ error: 'course_not_available', trace_id: traceId }, 400);
      }
      amount = Number(course.price);
      title = course.title;
    } else if (
      (itemType === 'novel_subscription' || itemType === 'novel-subscription') &&
      itemId
    ) {
      const { data: plan, error } = await admin
        .from('novel_subscription_plans')
        .select('id, name, price, new_price, is_discount, is_active')
        .eq('id', itemId)
        .single();
      if (error || !plan?.is_active) {
        return jsonResponse({ error: 'novel_subscription_plan_unavailable', trace_id: traceId }, 400);
      }
      amount = getPayableSubscriptionPrice(plan);
      title = `اشتراك الروايات - ${plan.name}`;
    } else {
      return jsonResponse({ error: 'invalid_payment_target', trace_id: traceId }, 400);
    }

    if (!Number.isFinite(amount) || amount <= 0 || Math.abs(requestedAmount - amount) > 0.01) {
      return jsonResponse({ error: 'invalid_payment_amount', trace_id: traceId }, 400);
    }

    const { data: student } = await admin.from('students')
      .select('name, phone').eq('id', user.id).maybeSingle();
    const phone = String(body.student_phone || student?.phone || user.phone || '')
      .replace(/\s+/g, '');

    const { data: attempt, error: attemptError } = await admin
      .from('offer_payment_attempts')
      .insert({
        student_id: user.id,
        offer_id: offerId,
        item_type: offerId ? null : itemType,
        item_id: offerId ? null : itemId,
        provider,
        amount,
        status: 'pending',
      })
      .select('id')
      .single();
    if (attemptError || !attempt) {
      log('attempt_creation_failed', { error: attemptError?.message });
      return jsonResponse({ error: 'attempt_creation_failed', trace_id: traceId }, 500);
    }

    const total = amount.toFixed(2);
    if (provider === 'fawaterak') {
      const config = fawaterakConfig!;
      const name = String(student?.name || body.student_name ||
        user.user_metadata?.name || 'طالب Q360').trim();
      const latinName = name.replace(/[^A-Za-z0-9 ._-]/g, '').trim();
      const [firstName, ...lastName] = latinName.split(/\s+/);
      const invoicePayload = {
        cartTotal: total,
        currency: 'EGP',
        customer: {
          first_name: firstName || 'Q360',
          last_name: lastName.join(' ') || 'Student',
          email: user.email || `${user.id}@q360education.com`,
          ...(phone ? { phone } : {}),
        },
        cartItems: [{ name: title.slice(0, 119), price: total, quantity: 1 }],
        payLoad: { attempt_id: attempt.id },
        redirectionUrls: {
          successUrl: `${config.siteUrl}/payment/success`,
          failUrl: `${config.siteUrl}/payment/fail`,
          pendingUrl: `${config.siteUrl}/payment/pending`,
          webhookUrl: config.webhookUrl,
        },
        sendEmail: false,
        sendSMS: false,
      };
      const providerResponse = await fetch(`${config.apiBaseUrl}/api/v2/createInvoiceLink`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${config.apiKey}`,
        },
        body: JSON.stringify(invoicePayload),
      });
      const providerData = await providerResponse.json().catch(() => null);
      const invoice = providerData?.data;
      let safePaymentUrl: string | null = null;
      try {
        const url = new URL(String(invoice?.url ?? ''));
        if (url.protocol === 'https:' &&
          (url.hostname === 'fawaterk.com' || url.hostname.endsWith('.fawaterk.com'))) {
          safePaymentUrl = url.toString();
        }
      } catch (_) {
        // Reject an invalid hosted checkout URL.
      }
      if (!providerResponse.ok || providerData?.status !== 'success' ||
        !safePaymentUrl || !invoice?.invoiceId || !invoice?.invoiceKey) {
        await admin.from('offer_payment_attempts').update({ status: 'failed' })
          .eq('id', attempt.id);
        log('provider_request_failed', { provider, attempt_id: attempt.id,
          http_status: providerResponse.status, provider_message: providerData?.message ?? null });
        return jsonResponse({ error: 'fawaterak_invoice_creation_failed', trace_id: traceId }, 502);
      }
      const invoiceId = String(invoice.invoiceId);
      const { error: updateError } = await admin.from('offer_payment_attempts').update({
        provider_invoice_id: invoiceId,
        payment_reference: String(invoice.invoiceKey),
      }).eq('id', attempt.id);
      if (updateError) {
        return jsonResponse({ error: 'failed_to_attach_invoice', trace_id: traceId }, 500);
      }
      return jsonResponse({ success: true, provider, payment_url: safePaymentUrl,
        invoice_id: invoiceId, attempt_id: attempt.id, trace_id: traceId });
    }
    const config = kashierConfig!;
    const payload = {
      expireAt: new Date(Date.now() + 30 * 60 * 1000).toISOString(),
      maxFailureAttempts: 3,
      paymentType: 'credit',
      amount: total,
      currency: 'EGP',
      order: attempt.id,
      merchantId: config.merchantId,
      merchantRedirect: encodeURI(config.merchantRedirect),
      display: 'ar',
      type: 'one-time',
      allowedMethods: paymentMethod,
      defaultMethod: paymentMethod,
      failureRedirect: true,
      description: title.slice(0, 119),
      customer: {
        email: user.email || `${user.id}@q360education.com`,
        reference: user.id,
      },
      serverWebhook: config.webhookUrl,
      enable3DS: true,
    };

    log('provider_request_started', { attempt_id: attempt.id, amount, title });
    const providerResponse = await fetch(
      `${config.apiBaseUrl}/v3/payment/sessions`,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: config.secretKey,
          'api-key': config.apiKey,
        },
        body: JSON.stringify(payload),
      },
    );
    const providerData = await providerResponse.json().catch(() => null);
    if (
      !providerResponse.ok || !providerData?._id || !providerData?.sessionUrl
    ) {
      await admin.from('offer_payment_attempts').update({ status: 'failed' })
        .eq('id', attempt.id);
      log('provider_request_failed', {
        attempt_id: attempt.id,
        http_status: providerResponse.status,
        provider_status: providerData?.status ?? null,
        provider_message: providerData?.message ?? null,
      });
      return jsonResponse({
        error: 'kashier_session_creation_failed',
        details: providerData?.message ?? 'Failed to create payment session',
        trace_id: traceId,
      }, 502);
    }

    const sessionId = String(providerData._id);
    const { error: updateError } = await admin.from('offer_payment_attempts')
      .update({
        provider_invoice_id: sessionId,
        payment_reference: attempt.id,
      })
      .eq('id', attempt.id);
    if (updateError) {
      return jsonResponse({ error: 'failed_to_attach_invoice', trace_id: traceId }, 500);
    }

    log('payment_session_created', { attempt_id: attempt.id, session_id: sessionId });
    return jsonResponse({
      success: true,
      provider,
      payment_url: providerData.sessionUrl,
      invoice_id: sessionId,
      invoice_key: null,
      attempt_id: attempt.id,
      trace_id: traceId,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : 'internal_error';
    log('unhandled_error', { error: message });
    return jsonResponse({ error: 'internal_error', message, trace_id: traceId }, 500);
  }
});
