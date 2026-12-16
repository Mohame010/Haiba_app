import { serve } from 'https://deno.land/std@0.177.0/http/server.ts';
import { createClient } from 'npm:@supabase/supabase-js@2.117.2';
import {
  corsHeaders,
  getKashierConfig,
} from '../_shared/kashier_config.ts';
import { fawaterakInvoiceIsPaid, fawaterakInvoiceMatches,
  fetchFawaterakInvoice, getFawaterakConfig } from '../_shared/fawaterak_config.ts';

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  const traceId = crypto.randomUUID();
  const respond = (body: Record<string, unknown>, status = 200) =>
    new Response(JSON.stringify({ ...body, trace_id: traceId }), {
      status,
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  const log = (event: string, details: Record<string, unknown> = {}) =>
    console.log(JSON.stringify({
      service: 'check-payment-status',
      event,
      trace_id: traceId,
      ...details,
    }));

  try {
    const authHeader = req.headers.get('Authorization');
    if (!authHeader?.startsWith('Bearer ')) return respond({ error: 'unauthorized' }, 401);
    const supabaseUrl = Deno.env.get('SUPABASE_URL');
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!supabaseUrl || !serviceRoleKey) {
      return respond({ error: 'server_configuration_error' }, 500);
    }
    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false },
    });
    const token = authHeader.replace('Bearer ', '').trim();
    const { data: { user }, error: authError } = await admin.auth.getUser(token);
    if (authError || !user) return respond({ error: 'unauthorized' }, 401);

    const body = await req.json().catch(() => ({}));
    const attemptId = typeof body.attempt_id === 'string' ? body.attempt_id : null;
    if (!attemptId) return respond({ error: 'invalid_attempt_id' }, 400);

    const { data: attempt, error: attemptError } = await admin
      .from('offer_payment_attempts')
      .select('id, student_id, status, provider, provider_invoice_id, payment_reference, amount')
      .eq('id', attemptId)
      .eq('student_id', user.id)
      .single();
    if (attemptError || !attempt) return respond({ error: 'attempt_not_found' }, 404);
    if (attempt.status === 'paid') return respond({ is_paid: true, status: 'paid' });
    if (!attempt.provider_invoice_id) {
      return respond({ is_paid: false, status: attempt.status, reason: 'invoice_missing' });
    }

    if (attempt.provider === 'fawaterak') {
      const config = getFawaterakConfig();
      if (!config.apiKey) return respond({ error: 'fawaterak_api_key_missing' }, 500);
      const invoice = await fetchFawaterakInvoice(config, String(attempt.provider_invoice_id));
      if (!fawaterakInvoiceMatches(invoice, attempt)) {
        return respond({ error: 'fawaterak_invoice_mismatch' }, 409);
      }
      if (fawaterakInvoiceIsPaid(invoice)) {
        const { error } = await admin.rpc('confirm_offer_payment_for_provider', {
          p_provider: 'fawaterak',
          p_provider_invoice_id: String(attempt.provider_invoice_id),
        });
        if (error) return respond({ error: 'payment_confirmation_failed' }, 502);
        return respond({ is_paid: true, status: 'paid', provider: 'fawaterak' });
      }
      return respond({ is_paid: false, status: attempt.status, provider: 'fawaterak' });
    }
    if (attempt.provider !== 'kashier') {
      return respond({ error: 'payment_provider_mismatch' }, 409);
    }
    const config = getKashierConfig();
    if (!config.secretKey) return respond({ error: 'kashier_secret_key_missing' }, 500);
    const providerResponse = await fetch(
      `${config.apiBaseUrl}/v3/payment/sessions/${encodeURIComponent(attempt.provider_invoice_id)}/payment`,
      {
        headers: {
          Accept: 'application/json',
          Authorization: config.secretKey,
        },
      },
    );
    const providerData = await providerResponse.json().catch(() => null);
    const session = providerData?.data;
    const providerAmount = Number(session?.amount);
    const expectedAmount = Number(attempt.amount);
    const amountMatches = Number.isFinite(providerAmount) &&
      Math.abs(providerAmount - expectedAmount) < 0.005;
    const normalizedStatus = String(session?.status ?? '').toUpperCase();
    const paymentMatches = session?.merchantOrderId === attempt.id &&
      session?.currency === 'EGP' && amountMatches;
    const paid = ['SUCCESS', 'PAID'].includes(normalizedStatus) && paymentMatches;
    log('provider_status_received', {
      attempt_id: attempt.id,
      session_id: attempt.provider_invoice_id,
      http_status: providerResponse.status,
      provider_status: session?.status ?? null,
      paid,
    });
    if (!providerResponse.ok || providerData?.message !== 'success' || !session) {
      return respond({
        error: 'kashier_status_lookup_failed',
        provider_message: providerData?.message ?? null,
      }, 502);
    }
    if (paid) {
      const { error: confirmError } = await admin.rpc('confirm_offer_payment_for_provider', {
        p_provider: 'kashier',
        p_provider_invoice_id: String(attempt.provider_invoice_id),
      });
      if (confirmError) {
        log('payment_confirmation_failed', { error: confirmError.message });
        return respond({ error: 'payment_confirmation_failed' }, 502);
      }
      return respond({ is_paid: true, status: 'paid' });
    }
    if (['FAILED', 'EXPIRED', 'ABANDONED', 'REJECTED'].includes(normalizedStatus)) {
      const status = normalizedStatus === 'EXPIRED' ? 'expired' : 'failed';
      const { error: updateError } = await admin
        .from('offer_payment_attempts')
        .update({ status })
        .eq('id', attempt.id)
        .eq('status', 'pending');
      if (updateError) return respond({ error: 'payment_status_update_failed' }, 500);
      return respond({ is_paid: false, status });
    }
    if (['SUCCESS', 'PAID'].includes(normalizedStatus) && !paymentMatches) {
      return respond({ error: 'payment_amount_or_order_mismatch' }, 409);
    }
    return respond({ is_paid: false, status: attempt.status });
  } catch (error) {
    const message = error instanceof Error ? error.message : 'internal_error';
    log('unhandled_error', { error: message });
    return respond({ error: 'internal_error', message }, 500);
  }
});
