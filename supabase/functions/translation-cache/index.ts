const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const encoder = new TextEncoder();
const hex = (bytes: Uint8Array) =>
  Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
const sha256 = async (value: string) =>
  hex(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value))));
const cleanLine = (value: string) => value.replace(/\s+/g, " ").trim();
const response = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

async function signedR2Request(method: "GET" | "PUT", key: string, body = "") {
  const account = Deno.env.get("R2_ACCOUNT_ID");
  const bucket = Deno.env.get("R2_BUCKET");
  const accessKey = Deno.env.get("R2_ACCESS_KEY_ID");
  const secret = Deno.env.get("R2_SECRET_ACCESS_KEY");
  if (!account || !bucket || !accessKey || !secret) {
    throw new Error("R2 credentials are not configured");
  }
  const host = `${account}.r2.cloudflarestorage.com`;
  const path = `/${bucket}/${key}`;
  const now = new Date().toISOString().replace(/[:-]|\.\d{3}/g, "");
  const date = now.slice(0, 8);
  const payloadHash = await sha256(body);
  const headers = `host:${host}\nx-amz-content-sha256:${payloadHash}\nx-amz-date:${now}\n`;
  const signedHeaders = "host;x-amz-content-sha256;x-amz-date";
  const canonical = `${method}\n${path}\n\n${headers}\n${signedHeaders}\n${payloadHash}`;
  const scope = `${date}/auto/s3/aws4_request`;
  const stringToSign = `AWS4-HMAC-SHA256\n${now}\n${scope}\n${await sha256(canonical)}`;
  async function hmac(keyBytes: Uint8Array, text: string) {
    const keyObject = await crypto.subtle.importKey(
      "raw", keyBytes, { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
    );
    return new Uint8Array(await crypto.subtle.sign("HMAC", keyObject, encoder.encode(text)));
  }
  const signingKey = await hmac(
    await hmac(
      await hmac(
        await hmac(encoder.encode(`AWS4${secret}`), date),
        "auto",
      ),
      "s3",
    ),
    "aws4_request",
  );
  const signature = hex(await hmac(signingKey, stringToSign));
  return fetch(`https://${host}${path}`, {
    method,
    headers: {
      "x-amz-content-sha256": payloadHash,
      "x-amz-date": now,
      "Authorization": `AWS4-HMAC-SHA256 Credential=${accessKey}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
      ...(method === "PUT" ? { "Content-Type": "text/plain; charset=utf-8" } : {}),
    },
    body: method === "PUT" ? body : undefined,
    signal: AbortSignal.timeout(8000),
  });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { headers: cors });
  if (request.method !== "POST") return response({ error: "Method not allowed" }, 405);
  try {
    const auth = request.headers.get("Authorization");
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    if (!auth || !supabaseUrl || !anonKey) return response({ error: "Unauthorized" }, 401);
    const user = await fetch(`${supabaseUrl}/auth/v1/user`, {
      headers: { Authorization: auth, apikey: anonKey },
      signal: AbortSignal.timeout(3000),
    });
    if (!user.ok) return response({ error: "Unauthorized" }, 401);

    const input = await request.json();
    const action = input.action;
    const kind = input.kind;
    const id = input.id;
    const rawSources = input.sources;
    if (!["video", "podcast", "novel"].includes(kind) ||
        typeof id !== "string" || !id.trim() || id.length > 200 ||
        !Array.isArray(rawSources) || rawSources.length === 0 ||
        rawSources.length > 3000 ||
        rawSources.some((item) => typeof item !== "string" || item.length > 5000)) {
      return response({ error: "Invalid source" }, 400);
    }
    const sources = rawSources.map(cleanLine);
    if (sources.some((item) => !item)) return response({ error: "Empty source" }, 400);
    const contentHash = await sha256(sources.join("\u0000"));
    const objectId = await sha256(id);
    const key = `translations/v1/${kind}/${objectId}/${contentHash}.txt`;
    const existing = await signedR2Request("GET", key);
    if (existing.ok) {
      const text = await existing.text();
      const lines = text.replace(/\r/g, "").trimEnd().split("\n");
      if (lines[0] === "Q360-TRANSLATIONS-V1" &&
          lines.length === 1 + sources.length * 2 &&
          sources.every((source, index) => lines[1 + index * 2] === source)) {
        return response({
          found: true,
          translations: sources.map((_, index) => lines[2 + index * 2]),
        });
      }
    } else if (existing.status !== 404) {
      return response({ error: "R2 read failed" }, 503);
    }
    if (action === "get") return response({ found: false });
    if (action !== "put") return response({ error: "Invalid action" }, 400);
    const rawTranslations = input.translations;
    if (!Array.isArray(rawTranslations) || rawTranslations.length !== sources.length ||
        rawTranslations.some((item) => typeof item !== "string" || item.length > 10000)) {
      return response({ error: "Invalid translations" }, 400);
    }
    const translations = rawTranslations.map(cleanLine);
    if (translations.some((item) => !item)) return response({ error: "Incomplete translations" }, 400);
    const text = [
      "Q360-TRANSLATIONS-V1",
      ...sources.flatMap((source, index) => [source, translations[index]]),
    ].join("\n") + "\n";
    const uploaded = await signedR2Request("PUT", key, text);
    if (!uploaded.ok) return response({ error: "R2 upload failed" }, 503);
    return response({ found: true, uploaded: true });
  } catch (_) {
    return response({ error: "Translation cache unavailable" }, 503);
  }
});
