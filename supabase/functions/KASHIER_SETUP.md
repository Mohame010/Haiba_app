# Kashier setup for Q360 Education

The Flutter app calls the existing `fawaterak-*` Edge Function routes for
backwards compatibility. When `active_payment_gateway` is `kashier`, those
routes use Kashier Payment Sessions. See `PAYMENT_GATEWAYS_SETUP.md` for the
Supabase switch and Fawaterak configuration.
Kashier credentials belong in Supabase Edge Function secrets, never in Flutter.

## Required Kashier credentials

Create or copy the credentials for the same mode in the Kashier dashboard:

- `KASHIER_API_KEY`: Payment API Key. Sent as `api-key` and used to verify
  `x-kashier-signature` webhook signatures.
- `KASHIER_SECRET_KEY`: Secret Key. Sent as the raw `Authorization` header
  value, without `Bearer`. Give it Payment sessions: Read and Write, and
  Transactions: Read permissions so it can create and verify sessions.
- `KASHIER_MERCHANT_ID`: Your MID, sent as `merchantId` when opening a session.

Set them in the Supabase project:

```powershell
supabase secrets set KASHIER_API_KEY="YOUR_PAYMENT_API_KEY"
supabase secrets set KASHIER_SECRET_KEY="YOUR_SECRET_KEY"
supabase secrets set KASHIER_MERCHANT_ID="MID-XXXX-XXXX"
supabase secrets set KASHIER_ENV="test"
```

`KASHIER_ENV` is optional and defaults to `test`. Use `live` only after
Kashier has activated the account and replace all three credentials with the
live-mode values. Test keys must be used with the test API and live keys with
the live API.

Optional overrides:

```powershell
supabase secrets set SITE_URL="https://q360education.com"
supabase secrets set KASHIER_MERCHANT_REDIRECT_URL="https://q360education.com/payment/success"
supabase secrets set KASHIER_WEBHOOK_URL="https://YOUR_PROJECT_REF.supabase.co/functions/v1/fawaterak-webhook"
```

By default, the redirect uses `SITE_URL/payment/success` and the webhook URL
uses the deployed Supabase project URL. The create function sends this webhook
URL with each payment session.

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are supplied to deployed Edge
Functions by Supabase. Do not expose the service-role key to the client.

## Deploy

```powershell
supabase functions deploy fawaterak-create-invoice
supabase functions deploy fawaterak-check-status
supabase functions deploy fawaterak-webhook --no-verify-jwt
```

The webhook is intentionally public at the HTTP layer; it authenticates the
event using Kashier's HMAC signature and `KASHIER_API_KEY`.
