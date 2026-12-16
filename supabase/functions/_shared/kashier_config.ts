export interface KashierEnvConfig {
  apiBaseUrl: string;
  apiKey: string;
  secretKey: string;
  merchantId: string;
  merchantRedirect: string;
  webhookUrl: string;
  mode: 'test' | 'live';
}

export function getKashierConfig(): KashierEnvConfig {
  const mode = Deno.env.get('KASHIER_ENV') === 'live' ? 'live' : 'test';
  const siteUrl = Deno.env.get('SITE_URL') || 'https://q360education.com';
  const supabaseUrl = Deno.env.get('SUPABASE_URL') || '';

  return {
    apiBaseUrl: (Deno.env.get('KASHIER_BASE_URL') ||
      (mode === 'live' ? 'https://api.kashier.io' : 'https://test-api.kashier.io'))
      .replace(/\/+$/, ''),
    apiKey: Deno.env.get('KASHIER_API_KEY') || '',
    secretKey: Deno.env.get('KASHIER_SECRET_KEY') || '',
    merchantId: Deno.env.get('KASHIER_MERCHANT_ID') || '',
    merchantRedirect: Deno.env.get('KASHIER_MERCHANT_REDIRECT_URL') ||
      `${siteUrl}/payment/success`,
    webhookUrl: Deno.env.get('KASHIER_WEBHOOK_URL') ||
      `${supabaseUrl.replace(/\/+$/, '')}/functions/v1/fawaterak-webhook`,
    mode,
  };
}

export const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
};
