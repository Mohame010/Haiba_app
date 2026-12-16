import { serve } from 'https://deno.land/std@0.177.0/http/server.ts';
import { createClient } from 'npm:@supabase/supabase-js@2.117.2';
import { constantTimeEqual } from '../_shared/constant_time.ts';
import { getKashierConfig } from '../_shared/kashier_config.ts';

type KashierEventData = Record<string, unknown> & {
  signatureKeys?: unknown;
};

async function hmacSha256Hex(secret: string, value: string): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign('HMAC', key, encoder.encode(value));
  return Array.from(new Uint8Array(signature))
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
}

serve(async (req) => {
  if (req.method !== 'POST') return new Response('Method not allowed', { status: 405 });
  try {
    const config = getKashierConfig();
    if (!config.apiKey) {
      return Response.json({ error: 'kashier_api_key_not_configured' }, { status: 500 });
    }

    const payload = await req.json().catch(() => null);
    const eventData = payload?.data as KashierEventData | undefined;
    const signature = req.headers.get('x-kashier-signature') || '';
    const signatureKeys = eventData?.signatureKeys;
    if (
      !eventData || !Array.isArray(signatureKeys) ||
      !signatureKeys.every((key) => typeof key === 'string') || !signature
    ) {
      return Response.json({ error: 'invalid_webhook_payload' }, { status: 400 });
    }

    const keys = [...signatureKeys as string[]].sort();
    const requiredKeys = ['amount', 'currency', 'merchantOrderId', 'status'];
    if (requiredKeys.some((key) => !keys.includes(key))) {
      return Response.json({ error: 'unsigned_required_fields' }, { status: 400 });
    }
    const signaturePayload = keys.map((key) => {
      if (!(key in eventData)) throw new Error(`signature_field_missing:${key}`);
      return `${key}=${encodeURIComponent(String(eventData[key]))}`;
    }).join('&');
    const expectedSignature = await hmacSha256Hex(config.apiKey, signaturePayload);
    if (!constantTimeEqual(expectedSignature, signature.toLowerCase())) {
      return Response.json({ error: 'invalid_signature' }, { status: 401 });
    }

    // Kashier sends signed notifications for pending and failed operations too.
    if (
      payload.event !== 'pay' ||
      String(eventData.status).toUpperCase() !== 'SUCCESS'
    ) {
      return new Response(null, { status: 200 });
    }

    const attemptId = String(eventData.merchantOrderId ?? '');
    const supabaseUrl = Deno.env.get('SUPABASE_URL');
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!supabaseUrl || !serviceRoleKey) {
      return Response.json({ error: 'database_configuration_error' }, { status: 500 });
    }
    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false },
    });
    const { data: attempt, error: attemptError } = await admin
      .from('offer_payment_attempts')
      .select('id, provider, provider_invoice_id, amount, status')
      .eq('id', attemptId)
      .maybeSingle();
    if (attemptError) {
      return Response.json({ error: 'payment_attempt_lookup_failed' }, { status: 500 });
    }
    if (!attempt) return Response.json({ error: 'payment_attempt_not_found' }, { status: 404 });
    if (attempt.status === 'paid') return new Response(null, { status: 200 });
    if (attempt.provider !== 'kashier' || !attempt.provider_invoice_id) {
      return Response.json({ error: 'payment_provider_mismatch' }, { status: 409 });
    }

    const amount = Number(eventData.amount);
    const expectedAmount = Number(attempt.amount);
    // Kashier's API response uses major units; webhook examples can use minor units.
    const amountMatches = Number.isFinite(amount) && (
      Math.abs(amount - expectedAmount) < 0.005 ||
      Math.abs(amount / 100 - expectedAmount) < 0.005
    );
    if (eventData.currency !== 'EGP' || !amountMatches) {
      return Response.json({ error: 'payment_amount_or_currency_mismatch' }, { status: 400 });
    }

    const { error } = await admin.rpc('confirm_offer_payment_for_provider', {
      p_provider: 'kashier',
      p_provider_invoice_id: String(attempt.provider_invoice_id),
    });
    if (error) {
      return Response.json({ error: 'payment_confirmation_failed' }, { status: 500 });
    }
    return new Response(null, { status: 200 });
  } catch (error) {
    const message = error instanceof Error ? error.message : 'internal_error';
    console.error(JSON.stringify({ service: 'kashier-webhook', error: message }));
    return Response.json({ error: 'internal_error' }, { status: 500 });
  }
});
