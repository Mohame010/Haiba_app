import { createClient } from 'npm:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const json = (body: unknown, status = 200) => new Response(
  JSON.stringify(body),
  { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
);

const sha256 = async (value: string) => {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
};

const emailPattern = /^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$/;

const secretKey = () => {
  const keys = Deno.env.get('SUPABASE_SECRET_KEYS');
  if (keys) {
    try {
      const parsed = JSON.parse(keys) as Record<string, string>;
      if (parsed.default) return parsed.default;
    } catch {
      console.error('[send-email-otp] invalid secret keys');
    }
  }
  const legacy = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (legacy) return legacy;
  throw new Error('missing_supabase_secret_key');
};

const createOtp = () => {
  const bytes = new Uint32Array(1);
  crypto.getRandomValues(bytes);
  return String(100000 + (bytes[0] % 900000));
};

const otpHash = async (email: string, otp: string) =>
  sha256(`${email}:${otp}:${Deno.env.get('OTP_HASH_SALT') ?? 'q360-otp'}`);

const maskEmail = (email: string) => {
  const [local, domain] = email.split('@');
  if (!local || !domain) return '<invalid-email>';
  return `${local.slice(0, 2)}***@${domain}`;
};

Deno.serve(async (request) => {
  const requestId = crypto.randomUUID();
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ message: 'Method Not Allowed' }, 405);

  try {
    const body = await request.json();
    const action = body.action === 'reset'
      ? 'reset'
      : body.action === 'verify'
        ? 'verify'
        : 'signup';
    const email = String(body.email ?? '').trim().toLowerCase();
    console.log(
      `[send-email-otp][${requestId}] started`,
      JSON.stringify({ action, email: maskEmail(email) }),
    );
    if (!emailPattern.test(email)) {
      console.warn(`[send-email-otp][${requestId}] invalid email format`);
      return json({ success: false, message: 'البريد الإلكتروني غير صحيح.' }, 400);
    }
    if (action === 'signup' && typeof body.password !== 'string') {
      return json({ success: false, message: 'بيانات التسجيل غير مكتملة.' }, 400);
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL');
    // EmailJS is called only from this trusted Edge Function. Never put the
    // EmailJS private key in the Flutter app.
    const emailJsServiceId = Deno.env.get('EMAILJS_SERVICE_ID');
    const emailJsTemplateId = Deno.env.get('EMAILJS_TEMPLATE_ID');
    const emailJsPublicKey = Deno.env.get('EMAILJS_PUBLIC_KEY');
    const emailJsPrivateKey = Deno.env.get('EMAILJS_PRIVATE_KEY');
    if (!supabaseUrl) {
      console.error(`[send-email-otp][${requestId}] missing SUPABASE_URL`);
      return json({ success: false, debug_id: requestId, message: 'خدمة البريد غير متاحة حاليًا.' }, 503);
    }

    const admin = createClient(supabaseUrl, secretKey(), {
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const identifierHash = await sha256(email);

    if (action === 'verify') {
      const code = String(body.code ?? '');
      const purpose = body.purpose === 'reset' ? 'reset' : 'signup';
      if (!/^\d{6}$/.test(code)) {
        return json({ success: false, message: 'رمز التحقق غير صحيح.' });
      }
      const { data: records, error: lookupError } = await admin.rpc(
        'get_student_email_otp',
        { p_email_hash: identifierHash },
      );
      const record = Array.isArray(records) ? records[0] : records;
      if (lookupError || !record || record.used_at || record.purpose !== purpose ||
          new Date(record.expires_at).getTime() <= Date.now()) {
        return json({ success: false, message: 'انتهت صلاحية الرمز. اطلب رمزًا جديدًا.' });
      }
      if (Number(record.attempts) >= 5) {
        return json({ success: false, message: 'تم تجاوز عدد المحاولات. اطلب رمزًا جديدًا.' });
      }
      if ((await otpHash(email, code)) !== record.code_hash) {
        await admin.rpc('increment_student_email_otp_attempt', {
          p_email_hash: identifierHash,
        });
        return json({ success: false, message: 'رمز التحقق غير صحيح.' });
      }
      const { data: markedVerified, error: markError } = await admin.rpc(
        purpose === 'reset'
          ? 'verify_student_email_password_reset'
          : 'verify_student_email_signup',
        { p_email_hash: identifierHash },
      );
      if (markError || (purpose === 'signup' && markedVerified !== true)) {
        throw markError ?? new Error('email_otp_verification_not_recorded');
      }
      return json({ success: true, message: 'تم التحقق من البريد الإلكتروني بنجاح.' });
    }

    const { data: emailExists, error: emailLookupError } = await admin.rpc(
      'auth_email_exists',
      { p_email: email },
    );
    if (emailLookupError) throw emailLookupError;
    if (action === 'signup' && emailExists === true) {
      return json({
        success: false,
        email_registered: true,
        message: 'يوجد حساب مرتبط بهذا البريد الإلكتروني بالفعل. جرّب تسجيل الدخول أو استخدم بريدًا آخر.',
      });
    }
    if (action === 'reset' && emailExists !== true) {
      return json({
        success: false,
        message: 'لا يوجد حساب مرتبط بهذا البريد الإلكتروني. استخدم بريدًا آخر أو جرّب رقم الهاتف.',
      }, 404);
    }

    if (action === 'reset') {
      const { data: weekly, error: weeklyError } = await admin.rpc(
        'reserve_password_reset_weekly',
        { p_identifier_hash: identifierHash },
      );
      if (weeklyError) throw weeklyError;
      if (weekly?.allowed !== true) {
        return json({
          success: false,
          is_rate_limited: true,
          support_phone: weekly?.support_phone,
          message: 'يمكنك تغيير كلمة المرور مرة واحدة فقط كل أسبوع. تواصل مع الدعم إذا كنت تحتاج مساعدة.',
        }, 429);
      }
    }

    if (!emailJsServiceId || !emailJsTemplateId || !emailJsPublicKey ||
        !emailJsPrivateKey) {
      console.error(
        `[send-email-otp][${requestId}] missing EmailJS secrets`,
        JSON.stringify({
          serviceId: Boolean(emailJsServiceId),
          templateId: Boolean(emailJsTemplateId),
          publicKey: Boolean(emailJsPublicKey),
          privateKey: Boolean(emailJsPrivateKey),
        }),
      );
      return json({ success: false, debug_id: requestId, message: 'خدمة البريد غير متاحة حاليًا.' }, 503);
    }

    const { data: limit, error: limitError } = await admin.rpc(
      'reserve_student_email_otp_send',
      { p_email_hash: identifierHash },
    );
    if (limitError) {
      console.error(
        `[send-email-otp][${requestId}] reserve email limit failed`,
        JSON.stringify({ message: limitError.message, code: limitError.code }),
      );
      throw limitError;
    }
    if (limit?.allowed !== true) {
      return json({
        success: false,
        is_rate_limited: true,
        message: 'وصلت للحد المسموح لإرسال الأكواد على هذا البريد. حاول لاحقًا.',
      }, 429);
    }

    const otp = createOtp();
    const { error: saveError } = await admin.rpc('upsert_student_email_otp', {
      p_email_hash: identifierHash,
      p_code_hash: await otpHash(email, otp),
      p_expires_at: new Date(Date.now() + 5 * 60 * 1000).toISOString(),
      p_purpose: action,
    });
    if (saveError) {
      console.error(
        `[send-email-otp][${requestId}] save OTP failed`,
        JSON.stringify({ message: saveError.message, code: saveError.code }),
      );
      throw saveError;
    }

    console.log(`[send-email-otp][${requestId}] calling EmailJS`);

    const emailResponse = await fetch('https://api.emailjs.com/api/v1.0/email/send', {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        service_id: emailJsServiceId,
        template_id: emailJsTemplateId,
        user_id: emailJsPublicKey,
        accessToken: emailJsPrivateKey,
        template_params: {
          to_email: email,
          email,
          otp,
          code: otp,
          otp_code: otp,
          verification_code: otp,
          passcode: otp,
          purpose: action,
          subject: action === 'reset'
            ? 'رمز تغيير كلمة المرور - Q360'
            : 'رمز تفعيل حسابك - Q360',
          app_name: 'Q360 Education',
        },
      }),
    });
    if (!emailResponse.ok) {
      const providerDetails = await emailResponse.text();
      console.error(
        '[send-email-otp] EmailJS error',
        JSON.stringify({ requestId, status: emailResponse.status }),
        providerDetails.slice(0, 500),
      );
      return json({ success: false, debug_id: requestId, message: 'حدث خطأ في خدمة البريد، جرّب إرسال الرمز بطريقة أخرى.' }, 502);
    }

    console.log(
      `[send-email-otp][${requestId}] EmailJS accepted message`,
      JSON.stringify({ status: emailResponse.status }),
    );
    return json({
      success: true,
      message: action === 'reset'
        ? 'تم إرسال رمز تغيير كلمة المرور إلى بريدك الإلكتروني.'
        : 'تم إرسال رمز التفعيل إلى بريدك الإلكتروني.',
      expires_at: new Date(Date.now() + 5 * 60 * 1000).toISOString(),
      next_resend_at: new Date(Date.now() + 60 * 1000).toISOString(),
      cooldown_seconds: 60,
    });
  } catch (error) {
    console.error(
      `[send-email-otp][${requestId}] failed`,
      error instanceof Error ? error.stack ?? error.message : String(error),
    );
    return json({ success: false, debug_id: requestId, message: 'حدث خطأ في خدمة البريد، جرّب إرسال الرمز بطريقة أخرى.' }, 500);
  }
});
