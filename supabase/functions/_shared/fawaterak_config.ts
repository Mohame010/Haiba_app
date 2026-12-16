export interface FawaterakConfig {
  apiKey: string;
  vendorKey: string;
  apiBaseUrl: string;
  siteUrl: string;
  webhookUrl: string;
}

export function getFawaterakConfig(): FawaterakConfig {
  const supabaseUrl = (Deno.env.get('SUPABASE_URL') || '').replace(/\/+$/, '');
  const mode = Deno.env.get('FAWATERAK_ENV') === 'live' ? 'live' : 'test';
  return {
    apiKey: Deno.env.get('FAWATERAK_API_KEY') || '',
    vendorKey: Deno.env.get('FAWATERAK_VENDOR_KEY') || '',
    apiBaseUrl: (Deno.env.get('FAWATERAK_BASE_URL') ||
      (mode === 'live' ? 'https://app.fawaterk.com' : 'https://staging.fawaterk.com'))
      .replace(/\/+$/, ''),
    siteUrl: (Deno.env.get('SITE_URL') || 'https://q360education.com').replace(/\/+$/, ''),
    webhookUrl: Deno.env.get('FAWATERAK_WEBHOOK_URL') ||
      `${supabaseUrl}/functions/v1/fawaterak-paid_json`,
  };
}

export async function fetchFawaterakInvoice(config: FawaterakConfig, invoiceId: string) {
  const response = await fetch(
    `${config.apiBaseUrl}/api/v2/getInvoiceData/${encodeURIComponent(invoiceId)}`,
    { headers: { Authorization: `Bearer ${config.apiKey}`, Accept: 'application/json' } },
  );
  const data = await response.json().catch(() => null);
  if (!response.ok || data?.status !== 'success' || !data?.data) {
    throw new Error('fawaterak_status_lookup_failed');
  }
  return data.data as Record<string, unknown>;
}

export function fawaterakInvoiceMatches(
  invoice: Record<string, unknown>,
  attempt: { provider_invoice_id: string; payment_reference: string; amount: number },
): boolean {
  const total = Number(invoice.total);
  // The provider's total may include a commission; it must cover the item price.
  return String(invoice.invoice_id) === String(attempt.provider_invoice_id) &&
    String(invoice.invoice_key) === String(attempt.payment_reference) &&
    invoice.currency === 'EGP' &&
    Number.isFinite(total) && total + 0.005 >= Number(attempt.amount);
}

export function fawaterakInvoiceIsPaid(invoice: Record<string, unknown>): boolean {
  return invoice.paid === 1 || invoice.paid === true || invoice.paid === '1';
}
