import { createClient } from 'npm:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const json = (body: unknown, status = 200) => new Response(
  JSON.stringify(body),
  { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
);

const normalizePhone = (value: string) => {
  const digits = value.replace(/[^0-9]/g, '');
  if (/^01\d{9}$/.test(digits)) return `+2${digits}`;
  if (/^1\d{9}$/.test(digits)) return `+20${digits}`;
  if (/^20(1\d{9})$/.test(digits)) return `+${digits}`;
  return null;
};

const sha256 = async (value: string) => {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest)).map((byte) => byte.toString(16).padStart(2, '0')).join('');
};

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  try {
    const body = await request.json();
    const email = String(body.email ?? '').trim().toLowerCase();
    const phone = normalizePhone(String(body.phone ?? ''));
    const password = String(body.password ?? '');
    if ((!phone && !email) || password.length < 6 || password.length > 50 || /\s/.test(password)) {
      return json({ success: false, message: 'بيانات تغيير كلمة المرور غير صحيحة.' }, 400);
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL');
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    if (!supabaseUrl || !serviceKey) return json({ success: false, message: 'الخدمة غير متاحة حاليًا.' }, 503);
    const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

    const identifierHash = await sha256(phone ?? email);
    const { data: verified, error: verifyError } = await admin.rpc(
      email
        ? 'consume_verified_student_email_reset'
        : 'consume_verified_student_sms_reset',
      email ? { p_email_hash: identifierHash } : { p_phone_hash: identifierHash },
    );
    if (verifyError || verified !== true) {
      return json({ success: false, message: 'انتهت جلسة التحقق. اطلب رمزًا جديدًا.' }, 403);
    }

    let userId: string | null = null;
    if (email) {
      const { data, error } = await admin.rpc('auth_user_id_by_email', { p_email: email });
      if (error) throw error;
      userId = data as string | null;
    } else {
      const { data: student, error: studentError } = await admin
        .from('students')
        .select('id')
        .eq('phone', phone!.replace('+20', '0'))
        .maybeSingle();
      if (!studentError) userId = student?.id ?? null;
    }
    if (!userId) return json({ success: false, message: 'لم يتم العثور على الحساب.' }, 404);

    const { error: updateError } = await admin.auth.admin.updateUserById(
      userId,
      { password },
    );
    if (updateError) throw updateError;
    return json({ success: true, message: 'تم تغيير كلمة المرور بنجاح.' });
  } catch (error) {
    console.error('[reset-password] failed', error);
    return json({ success: false, message: 'حدث خطأ أثناء تغيير كلمة المرور.' }, 500);
  }
});
