# Shared translation cache

The app checks a complete chapter, video, or podcast translation in a local text file and then through the `translation-cache` Supabase Edge Function before starting Gemini. When Gemini finishes all paragraphs, the app writes the text file locally and asks the function to upload it to Cloudflare R2. The function keeps the R2 credentials on the server and checks for an existing object before uploading.

## Deployment

Create an R2 bucket and an API token with object read and write access to that bucket. Configure these Supabase Edge Function secrets in the Supabase dashboard:

| Secret | Value |
| --- | --- |
| `R2_ACCOUNT_ID` | Cloudflare account ID |
| `R2_BUCKET` | R2 bucket name |
| `R2_ACCESS_KEY_ID` | R2 API token access key ID |
| `R2_SECRET_ACCESS_KEY` | R2 API token secret access key |

Then deploy `translation-cache` with JWT verification enabled. The function also uses Supabase's standard `SUPABASE_URL` and `SUPABASE_ANON_KEY` environment variables and verifies that the request belongs to a signed-in user.

The R2 text object has a version header and then alternating source and Arabic translation lines. The object key includes a hash of the content ID and all source paragraphs, so changes to a transcript or chapter create a new cache entry. The app caches downloaded objects in its application support directory.
