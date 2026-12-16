# Switching payment gateways

Apply `202612110001_payment_gateway_switch.sql` before deploying the functions.
The setting applies to new attempts; existing attempts keep the provider saved
in `offer_payment_attempts.provider`.

```sql
update public.app_settings
set value = '{"provider":"fawaterak"}'::jsonb, updated_at = now()
where key = 'active_payment_gateway';
-- Switch back with {"provider":"kashier"}.
```

Keep Kashier secrets from `KASHIER_SETUP.md` for any open Kashier attempts.
For Fawaterak, set these Edge Function secrets from the same test or live account:

```powershell
supabase secrets set FAWATERAK_API_KEY="YOUR_API_KEY"
supabase secrets set FAWATERAK_VENDOR_KEY="YOUR_VENDOR_KEY"
supabase secrets set FAWATERAK_ENV="test"
supabase secrets set SITE_URL="https://q360education.com"
```

`FAWATERAK_ENV=live` uses `https://app.fawaterk.com`; `test` uses
`https://staging.fawaterk.com`. `FAWATERAK_BASE_URL` and
`FAWATERAK_WEBHOOK_URL` are optional overrides. Set the Fawaterak paid JSON
webhook in its dashboard to:

`https://YOUR_PROJECT_REF.supabase.co/functions/v1/fawaterak-paid_json`

Deploy after applying the migration:

```powershell
supabase functions deploy fawaterak-create-invoice
supabase functions deploy fawaterak-check-status
supabase functions deploy fawaterak-webhook --no-verify-jwt
supabase functions deploy fawaterak-paid_json --no-verify-jwt
```

Test a successful and a pending payment in staging before changing the setting
to Fawaterak. Both webhook routes authenticate provider callbacks with HMAC;
the Fawaterak route also checks the invoice with Fawaterak before granting access.
