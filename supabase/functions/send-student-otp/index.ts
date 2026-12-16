import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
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

const rateLimitMessage =
  "وصلت للحد المسموح لإرسال الأكواد. تم إيقاف الإرسال لهذا الرقم لمدة 24 ساعة.";

const otpHash = async (phone: string, code: string) =>
  sha256(`${phone}:${code}:${Deno.env.get("OTP_HASH_SALT") ?? "q360-otp"}`);

const createOtp = () => {
  const bytes = new Uint32Array(1);
  crypto.getRandomValues(bytes);
  return String(100000 + (bytes[0] % 900000));
};

const sendSmsWithTraccar = async (phone: string, code: string) => {
  const url = Deno.env.get("TRACCAR_SMS_GATEWAY_URL");
  const token = Deno.env.get("TRACCAR_SMS_GATEWAY_TOKEN");
  if (!url || !token) {
    console.error("Traccar SMS Gateway is not configured");
    return false;
  }

  const response = await fetch(url, {
    method: "POST",
    headers: {
      "Authorization": token,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      to: phone,
      message: `كود تفعيل حساب Q360 Education هو: ${code}. صالح لمدة 5 دقائق.`,
    }),
  });
  return response.ok;
};

const twilioVerifyRequest = async (
  path: string,
  params: Record<string, string>,
) => {
  const accountSid = Deno.env.get("TWILIO_ACCOUNT_SID");
  const authToken = Deno.env.get("TWILIO_AUTH_TOKEN");
  const serviceSid = Deno.env.get("TWILIO_VERIFY_SERVICE_SID");
  if (!accountSid || !authToken || !serviceSid) {
    throw new Error("missing_twilio_verify_configuration");
  }
  return fetch(
    `https://verify.twilio.com/v2/Services/${serviceSid}/${path}`,
    {
      method: "POST",
      headers: {
        Authorization: `Basic ${btoa(`${accountSid}:${authToken}`)}`,
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: new URLSearchParams(params),
    },
  );
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ message: "Method Not Allowed" }, 405);

  try {
    const body = await req.json();
    const action = body.action;
    const normalized = normalizeEgyptianPhone(String(body.phone ?? ""));
    const channel = body.channel === "sms" ? "sms" : "whatsapp";
    if (!normalized || !["signup", "otp", "resend", "reset", "verify-sms", "verify-whatsapp"].includes(action)) {
      return json({ message: "Invalid OTP request" }, 400);
    }

    if (action === "signup" && typeof body.password !== "string") {
      return json({ message: "Invalid registration request" }, 400);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !serviceRoleKey) {
      console.error("OTP function is missing Supabase configuration");
      return json({ message: "OTP service is not configured" }, 503);
    }

    const serviceClient = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    if (action === "reset") {
      const { data: registered, error: registrationError } = await serviceClient.rpc(
        "check_phone_registration_server",
        {
          p_phone_e164: normalized.e164,
          p_phone_local: normalized.local,
          p_client_key: await sha256(
            req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ?? "unknown",
          ),
        },
      );
      if (registrationError) {
        return json({ success: false, message: "تعذر التحقق من الحساب، حاول مرة أخرى." }, 503);
      }
      if (registered !== true) {
        return json({
          success: false,
          message: "لا يوجد حساب مرتبط بهذا الرقم. استخدم رقمًا آخر أو جرّب البريد الإلكتروني.",
        }, 404);
      }
      const { data: weekly, error: weeklyError } = await serviceClient.rpc(
        "reserve_password_reset_weekly",
        { p_identifier_hash: await sha256(normalized.e164) },
      );
      if (weeklyError) {
        console.error("Password reset weekly limit failed", weeklyError);
        return json({ success: false, message: "تعذر بدء تغيير كلمة المرور الآن." }, 503);
      }
      if (weekly?.allowed !== true) {
        return json({
          success: false,
          is_rate_limited: true,
          support_phone: weekly?.support_phone,
          message: "يمكنك تغيير كلمة المرور مرة واحدة فقط كل أسبوع. تواصل مع الدعم إذا كنت تحتاج مساعدة.",
        }, 429);
      }
    }

    if (action === "verify-sms") {
      const code = String(body.data?.code ?? "");
      const purpose = body.data?.purpose === "reset" ? "reset" : "signup";
      if (!/^\d{6}$/.test(code)) {
        return json({ success: false, message: "رمز التحقق غير صحيح." });
      }
      const phoneHash = await sha256(normalized.e164);
      const { data: records, error: recordError } = await serviceClient.rpc(
        "get_student_sms_otp",
        { p_phone_hash: phoneHash },
      );
      const record = Array.isArray(records) ? records[0] : records;
      if (recordError || !record || record.used_at || record.purpose !== purpose ||
          new Date(record.expires_at).getTime() <= Date.now()) {
        return json({ success: false, message: "انتهت صلاحية الكود. اطلب كودًا جديدًا." });
      }
      if (Number(record.attempts) >= 5) {
        return json({ success: false, message: "تم تجاوز عدد المحاولات. اطلب كودًا جديدًا." });
      }
      const isValid = (await otpHash(normalized.e164, code)) === record.code_hash;
      if (!isValid) {
        await serviceClient.rpc("increment_student_sms_otp_attempt", {
          p_phone_hash: phoneHash,
        });
        return json({ success: false, message: "رمز التحقق غير صحيح." });
      }
      const { data: markedVerified, error: markError } = await serviceClient.rpc(
        purpose === "reset"
          ? "verify_student_sms_password_reset"
          : "verify_student_sms_signup",
        { p_phone_hash: phoneHash },
      );
      if (markError || (purpose === "signup" && markedVerified !== true)) {
        throw markError ?? new Error("sms_otp_verification_not_recorded");
      }
      return json({ success: true, message: "تم التحقق من رقم الهاتف بنجاح." });
    }

    if (action === "verify-whatsapp") {
      const code = String(body.data?.code ?? "");
      const purpose = body.data?.purpose === "reset" ? "reset" : "signup";
      if (!/^\d{4,10}$/.test(code)) {
        return json({ success: false, message: "رمز التحقق غير صحيح." });
      }
      const verifyResponse = await twilioVerifyRequest("VerificationCheck", {
        To: normalized.e164,
        Code: code,
      });
      const verifyData = await verifyResponse.json();
      if (!verifyResponse.ok || verifyData.status !== "approved") {
        return json({ success: false, message: "رمز التحقق غير صحيح أو انتهت صلاحيته." });
      }
      const phoneHash = await sha256(normalized.e164);
      const { data: markedVerified, error: markError } = await serviceClient.rpc(
        purpose === "reset"
          ? "verify_student_sms_password_reset"
          : "verify_student_sms_signup",
        { p_phone_hash: phoneHash },
      );
      if (markError || (purpose === "signup" && markedVerified !== true)) {
        throw markError ?? new Error("whatsapp_otp_verification_not_recorded");
      }
      return json({ success: true, message: "تم التحقق من رقم الهاتف بنجاح." });
    }

    if (action === "signup") {
      const forwardedFor = req.headers.get("x-forwarded-for")
        ?.split(",")[0]
        ?.trim();
      const clientIp =
        forwardedFor || req.headers.get("cf-connecting-ip") || "unknown";
      const { data: registered, error: checkError } = await serviceClient.rpc(
        "check_phone_registration_server",
        {
          p_phone_e164: normalized.e164,
          p_phone_local: normalized.local,
          p_client_key: await sha256(clientIp),
        },
      );

      if (checkError) {
        if (checkError.message.includes("phone_check_rate_limit")) {
          return json({
            success: false,
            message: "محاولات كثيرة، يرجى الانتظار قليلًا ثم المحاولة.",
          });
        }
        console.error("OTP phone registration check failed", checkError);
        return json({
          success: false,
          message: "تعذر التحقق من رقم الهاتف، حاول مرة أخرى.",
        });
      }

      if (registered === true) {
        return json({
          success: false,
          phone_registered: true,
          message: "رقم الهاتف مسجل بالفعل، يمكنك تسجيل الدخول.",
        });
      }
    }

    const { data: limit, error: limitError } = await serviceClient.rpc(
      "reserve_student_otp_send",
      { p_phone_hash: await sha256(normalized.e164) },
    );
    if (limitError) {
      console.error("OTP rate limit reservation failed", limitError);
      return json({
        success: false,
        message: "تعذر إرسال كود التحقق الآن، حاول مرة أخرى.",
      });
    }

    if (limit?.allowed !== true) {
      return json({
        success: false,
        is_rate_limited: true,
        blocked_until: limit?.blocked_until,
        support_phone: limit?.support_phone,
        message: rateLimitMessage,
      });
    }

    if (channel === "sms") {
      const code = createOtp();
      const phoneHash = await sha256(normalized.e164);
      const { error: saveError } = await serviceClient.rpc(
        "upsert_student_sms_otp",
        {
          p_phone_hash: phoneHash,
          p_code_hash: await otpHash(normalized.e164, code),
          p_expires_at: new Date(Date.now() + 5 * 60 * 1000).toISOString(),
          p_purpose: action === "reset" || body.data?.purpose === "reset"
            ? "reset"
            : "signup",
        },
      );
      if (saveError || !(await sendSmsWithTraccar(normalized.e164, code))) {
        console.error("Traccar SMS send failed", saveError);
        return json({ success: false, message: "تعذر إرسال رسالة SMS الآن، حاول مرة أخرى." });
      }
      const now = Date.now();
      return json({
        success: true,
        message: action === "resend"
          ? "تم إعادة إرسال كود التحقق عبر SMS."
          : "تم إرسال كود التحقق عبر SMS.",
        expires_at: new Date(now + 5 * 60 * 1000).toISOString(),
        next_resend_at: new Date(now + 60 * 1000).toISOString(),
        cooldown_seconds: 60,
      });
    }

    const phoneHash = await sha256(normalized.e164);
    const purpose = action === "reset" || body.data?.purpose === "reset"
      ? "reset"
      : "signup";
    const { error: saveError } = await serviceClient.rpc(
      "upsert_student_sms_otp",
      {
        p_phone_hash: phoneHash,
        p_code_hash: await sha256("twilio-verify"),
        p_expires_at: new Date(Date.now() + 10 * 60 * 1000).toISOString(),
        p_purpose: purpose,
      },
    );
    if (saveError) throw saveError;

    const authResponse = await twilioVerifyRequest("Verifications", {
      To: normalized.e164,
      Channel: "whatsapp",
    });
    if (!authResponse.ok) {
      console.error("Twilio Verify rejected WhatsApp OTP request", {
        status: authResponse.status,
        response: await authResponse.text(),
      });
      return json({
        success: false,
        message: "تعذر إرسال كود التحقق. تأكد من الرقم وحاول مرة أخرى.",
      });
    }

    const now = Date.now();
    return json({
      success: true,
      message: action === "resend"
        ? "تم إعادة إرسال كود التحقق عبر واتساب."
        : "تم إرسال كود التحقق عبر واتساب.",
      expires_at: new Date(now + 10 * 60 * 1000).toISOString(),
      next_resend_at: new Date(now + 60 * 1000).toISOString(),
      cooldown_seconds: 60,
    });
  } catch (error) {
    console.error("send-student-otp failed", error);
    return json({
      success: false,
      message: "تعذر الاتصال بالخادم، تأكد من اتصال الإنترنت.",
    });
  }
});
