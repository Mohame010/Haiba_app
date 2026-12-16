import { createClient } from 'npm:@supabase/supabase-js@2';

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const json = (body: unknown, status = 200) => new Response(
  JSON.stringify(body),
  { status, headers: { ...headers, 'Content-Type': 'application/json' } },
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

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers });
  try {
    const body = await request.json();
    const email = String(body.email ?? '').trim().toLowerCase();
    const password = String(body.password ?? '');
    if (!email || password.length < 6 || password.length > 50 || /\s/.test(password)) {
      return json({ success: false, message: 'بيانات التسجيل غير صحيحة.' }, 400);
    }
    const url = Deno.env.get('SUPABASE_URL');
    const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!url || !key) return json({ success: false, message: 'الخدمة غير متاحة حاليًا.' }, 503);
    const admin = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: exists, error: lookupError } = await admin.rpc('auth_email_exists', { p_email: email });
    if (lookupError) throw lookupError;
    if (exists === true) {
      return json({ success: false, email_registered: true, message: 'يوجد حساب مرتبط بهذا البريد الإلكتروني بالفعل.' }, 409);
    }
    const { data: setting, error: settingError } = await admin
      .from('app_settings')
      .select('value')
      .eq('key', 'signup_verification')
      .maybeSingle();
    if (settingError) throw settingError;
    const verificationRequired = setting?.value?.enabled !== false;
    if (verificationRequired) {
      const { data: verified, error: verifyError } = await admin.rpc(
        'consume_verified_student_email_signup',
        { p_email_hash: await sha256(email) },
      );
      if (verifyError || verified !== true) {
        return json({
          success: false,
          message: 'انتهت جلسة التحقق. اطلب رمزًا جديدًا وحاول مرة أخرى.',
        }, 403);
      }
    }
    const { data, error } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: body.data ?? {},
    });
    if (error) throw error;
    return json({ success: true, user_id: data.user?.id });
  } catch (error) {
    console.error('[complete-email-signup] failed', error);
    return json({ success: false, message: 'تعذر إنشاء الحساب بعد التحقق، حاول مرة أخرى.' }, 500);
  }
});
