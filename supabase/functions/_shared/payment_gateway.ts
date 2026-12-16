import type { SupabaseClient } from 'npm:@supabase/supabase-js@2.117.2';

export type PaymentGateway = 'kashier' | 'fawaterak';

// This is read on every new checkout; an existing attempt uses its saved provider.
export async function getActivePaymentGateway(admin: SupabaseClient): Promise<PaymentGateway> {
  const { data, error } = await admin.from('app_settings')
    .select('value').eq('key', 'active_payment_gateway').maybeSingle();
  if (error) throw new Error('payment_gateway_setting_unavailable');
  const provider = data?.value?.provider ?? 'kashier';
  if (provider !== 'kashier' && provider !== 'fawaterak') {
    throw new Error('invalid_payment_gateway_setting');
  }
  return provider;
}
