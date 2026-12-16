import { createClient } from 'npm:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const json = (body: unknown, status = 200) => new Response(
  JSON.stringify(body),
  { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
);

const normalizeEgyptianPhone = (value: string) => {
  const digits = value.replace(/[^0-9]/g, '');
  if (/^01\d{9}$/.test(digits)) return `+2${digits}`;
  if (/^1\d{9}$/.test(digits)) return `+20${digits}`;
  if (/^20(1\d{9})$/.test(digits)) return `+${digits}`;
  return null;
};

const sha256 = async (value: string) => {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
};

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return json({ message: 'Method Not Allowed' }, 405);

  try {
    const body = await request.json();
    const phone = normalizeEgyptianPhone(String(body.phone ?? ''));
    const password = String(body.password ?? '');
    if (!phone || password.length < 6 || password.length > 50 || /\s/.test(password)) {
      return json({ success: false, message: 'بيانات التسجيل غير صحيحة.' }, 400);
    }

    const url = Deno.env.get('SUPABASE_URL');
    const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!url || !key) {
      return json({ success: false, message: 'الخدمة غير متاحة حاليًا.' }, 503);
    }

    const admin = createClient(url, key, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: setting, error: settingError } = await admin
      .from('app_settings')
      .select('value')
      .eq('key', 'signup_verification')
      .maybeSingle();
    if (settingError) throw settingError;
    const verificationRequired = setting?.value?.enabled !== false;
    if (verificationRequired) {
      const { data: verified, error: verifyError } = await admin.rpc(
        'consume_verified_student_sms_signup',
        { p_phone_hash: await sha256(phone) },
      );
      if (verifyError || verified !== true) {
        return json({
          success: false,
          message: 'انتهت جلسة التحقق. اطلب رمزًا جديدًا وحاول مرة أخرى.',
        }, 403);
      }
    }

    const { data, error } = await admin.auth.admin.createUser({
      phone,
      password,
      phone_confirm: true,
      user_metadata: body.data ?? {},
    });
    if (error) throw error;
    return json({ success: true, user_id: data.user?.id });
  } catch (error) {
    console.error('[complete-phone-signup] failed', error);
    return json({
      success: false,
      message: 'تعذر إنشاء الحساب بعد التحقق، حاول مرة أخرى.',
    }, 500);
  }
});
