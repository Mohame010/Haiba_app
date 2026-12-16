import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

const normalizeEgyptianPhone = (value: string) => {
  const digits = value.replace(/[^0-9]/g, "");
  if (/^01\d{9}$/.test(digits)) {
    return { e164: `+2${digits}`, local: digits };
  }
  if (/^1\d{9}$/.test(digits)) {
    return { e164: `+20${digits}`, local: `0${digits}` };
  }
  if (/^20(1\d{9})$/.test(digits)) {
    return { e164: `+${digits}`, local: `0${digits.slice(2)}` };
  }
  return null;
};

const sha256 = async (value: string) => {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ message: "Method Not Allowed" }, 405);

  try {
    const { phone } = await req.json();
    const normalized = normalizeEgyptianPhone(String(phone ?? ""));
    if (!normalized) return json({ message: "Invalid phone" }, 400);

    const forwardedFor = req.headers.get("x-forwarded-for")
      ?.split(",")[0]
      ?.trim();
    const clientIp =
      forwardedFor || req.headers.get("cf-connecting-ip") || "unknown";
    const clientKey = await sha256(clientIp);

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
      { auth: { persistSession: false, autoRefreshToken: false } },
    );
    const { data, error } = await supabase.rpc(
      "check_phone_registration_server",
      {
        p_phone_e164: normalized.e164,
        p_phone_local: normalized.local,
        p_client_key: clientKey,
      },
    );

    if (error) {
      if (error.message.includes("phone_check_rate_limit")) {
        return json({ message: "Too many attempts" }, 429);
      }
      if (error.code === "PGRST202") {
        console.error(
          "check_phone_registration_server is missing; apply migration " +
            "202610310001_phone_registration_check.sql",
          error,
        );
        return json({ message: "Registration check is not configured" }, 503);
      }
      console.error("check_phone_registration_server failed", error);
      return json({ message: "Registration check failed" }, 500);
    }

    return json({ registered: data === true });
  } catch (error) {
    console.error("check-phone-registration failed", error);
    return json({ message: "Bad request" }, 400);
  }
});
