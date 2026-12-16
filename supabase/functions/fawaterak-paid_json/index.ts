import { serve } from 'https://deno.land/std@0.177.0/http/server.ts';
import { createClient } from 'npm:@supabase/supabase-js@2.117.2';
import { constantTimeEqual } from '../_shared/constant_time.ts';
import { fawaterakInvoiceIsPaid, fawaterakInvoiceMatches,
  fetchFawaterakInvoice, getFawaterakConfig } from '../_shared/fawaterak_config.ts';

async function hmacSha256Hex(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const signature = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(message));
  return Array.from(new Uint8Array(signature))
    .map((byte) => byte.toString(16).padStart(2, '0')).join('');
}

serve(async (req) => {
  if (req.method !== 'POST') return new Response('Method not allowed', { status: 405 });
  try {
    const config = getFawaterakConfig();
    if (!config.vendorKey || !config.apiKey) {
      return Response.json({ error: 'fawaterak_configuration_missing' }, { status: 500 });
    }
    const body = await req.json().catch(() => null);
    const invoiceId = String(body?.invoice_id ?? '');
    const invoiceKey = String(body?.invoice_key ?? '');
    const paymentMethod = String(body?.payment_method ?? '');
    const hashKey = String(body?.hashKey ?? '').toLowerCase();
    if (!invoiceId || !invoiceKey || !paymentMethod || !hashKey) {
      return Response.json({ error: 'invalid_webhook_payload' }, { status: 400 });
    }
    const signedText = `InvoiceId=${invoiceId}&InvoiceKey=${invoiceKey}&PaymentMethod=${paymentMethod}`;
    const expected = await hmacSha256Hex(config.vendorKey, signedText);
    if (!constantTimeEqual(expected, hashKey)) {
      return Response.json({ error: 'invalid_signature' }, { status: 401 });
    }
    if (String(body.invoice_status).toLowerCase() !== 'paid') {
      return new Response(null, { status: 200 });
    }
    const url = Deno.env.get('SUPABASE_URL');
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!url || !serviceKey) {
      return Response.json({ error: 'server_configuration_error' }, { status: 500 });
    }
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
    const { data: attempt, error: lookupError } = await admin.from('offer_payment_attempts')
      .select('id, status, amount, provider_invoice_id, payment_reference').eq('provider', 'fawaterak')
      .eq('provider_invoice_id', invoiceId).eq('payment_reference', invoiceKey)
      .maybeSingle();
    if (lookupError || !attempt) {
      return Response.json({ error: 'payment_attempt_not_found' }, { status: 404 });
    }
    if (attempt.status === 'paid') return new Response(null, { status: 200 });

    // A valid signed callback is followed by an independent provider lookup.
    const invoice = await fetchFawaterakInvoice(config, invoiceId);
    if (!fawaterakInvoiceMatches(invoice, attempt) ||
      !fawaterakInvoiceIsPaid(invoice)) {
      return Response.json({ error: 'invoice_verification_failed' }, { status: 409 });
    }
    const { error } = await admin.rpc('confirm_offer_payment_for_provider', {
      p_provider: 'fawaterak', p_provider_invoice_id: invoiceId,
    });
    if (error) return Response.json({ error: 'payment_confirmation_failed' }, { status: 500 });
    return new Response(null, { status: 200 });
  } catch (error) {
    console.error(JSON.stringify({ service: 'fawaterak-webhook', error: String(error) }));
    return Response.json({ error: 'internal_error' }, { status: 500 });
  }
});
