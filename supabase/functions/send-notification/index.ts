import { serve } from 'https://deno.land/std@0.168.0/http/server.ts'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { JWT } from 'npm:google-auth-library'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
const serviceAccount = JSON.parse(Deno.env.get('FIREBASE_SERVICE_ACCOUNT') ?? '{}')
const projectId = serviceAccount.project_id as string | undefined

const allowedRoutes = new Set([
  '/main',
  '/lectures',
  '/lecture-details',
  '/exams',
  '/exam-details',
  '/leaderboard',
  '/notifications',
])

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, apikey, content-type, x-client-info, x-teacher-admin-token',
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })
}

function formatTimeTo12Hour(value: string) {
  return value.replace(/\b([01]?\d|2[0-3]):([0-5]\d)\b/g, (_, h, m) => {
    const hour = Number(h)
    return `${hour % 12 || 12}:${m} ${hour >= 12 ? 'مساءً' : 'صباحاً'}`
  })
}

async function accessToken() {
  if (!projectId || !serviceAccount.client_email || !serviceAccount.private_key) {
    throw new Error('FIREBASE_SERVICE_ACCOUNT is not configured')
  }
  const jwt = new JWT({
    email: serviceAccount.client_email,
    key: serviceAccount.private_key.replace(/\\n/g, '\n'),
    scopes: ['https://www.googleapis.com/auth/firebase.messaging'],
  })
  const tokens = await jwt.getAccessToken()
  if (!tokens.token) throw new Error('Could not obtain Firebase access token')
  return tokens.token
}

async function sendFcm(
  oauthToken: string,
  target: { topic: string } | { token: string },
  title: string,
  body: string,
  data: Record<string, string>,
) {
  const expiration = Math.floor(Date.now() / 1000) + 2_419_200
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${oauthToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        message: {
          ...target,
          notification: { title, body },
          data: { ...data, click_action: 'FLUTTER_NOTIFICATION_CLICK' },
          android: {
            priority: 'high',
            ttl: '2419200s',
            notification: {
              channel_id: 'education_notifications',
              sound: 'default',
            },
          },
          apns: {
            headers: {
              'apns-priority': '10',
              'apns-expiration': String(expiration),
            },
            payload: { aps: { sound: 'default', 'content-available': 1 } },
          },
        },
      }),
    },
  )
  const result = await response.json()
  if (!response.ok) throw new Error(JSON.stringify(result))
  return result
}

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405)

  try {
    const adminToken = req.headers.get('x-teacher-admin-token')?.trim()
    if (!adminToken) return json({ error: 'Teacher session is required' }, 401)

    const sessionClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { 'x-teacher-admin-token': adminToken } },
    })
    const { data: session, error: sessionError } = await sessionClient.rpc(
      'teacher_admin_current_session',
    )
    if (sessionError || !session?.teacher_id) {
      return json({ error: 'Teacher session expired' }, 401)
    }

    const payload = await req.json()
    const title = String(payload.title ?? '').trim()
    const rawBody = String(payload.body ?? '').trim()
    const body = formatTimeTo12Hour(rawBody)
    const targetType = payload.target_type === 'student' ? 'student' : 'all'
    const studentId = payload.student_id ? String(payload.student_id) : null
    const actionRoute = String(payload.action_route ?? '/notifications')
    const actionId = payload.action_id ? String(payload.action_id) : null

    if (!title || !body || title.length > 120 || body.length > 2000) {
      return json({ error: 'Invalid title or body' }, 400)
    }
    if (!allowedRoutes.has(actionRoute)) {
      return json({ error: 'Unsupported destination' }, 400)
    }
    if (targetType === 'student' && !studentId) {
      return json({ error: 'student_id is required' }, 400)
    }
    if (
      (actionRoute === '/lecture-details' || actionRoute === '/exam-details') &&
      !actionId
    ) {
      return json({ error: 'action_id is required for details pages' }, 400)
    }

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY)
    let studentsQuery = admin
      .from('students')
      .select('id')
      .eq('teacher_id', session.teacher_id)
      .eq('status', 'active')
      .eq('is_blocked', false)
    if (targetType === 'student') studentsQuery = studentsQuery.eq('id', studentId!)
    const { data: students, error: studentsError } = await studentsQuery
    if (studentsError) throw studentsError
    if (!students?.length) return json({ error: 'No matching students' }, 404)

    const rows = students.map((student) => ({
      teacher_id: session.teacher_id,
      student_id: student.id,
      title,
      body,
      action_route: actionRoute,
      action_id: actionId,
      data: { target_type: targetType },
    }))
    for (let offset = 0; offset < rows.length; offset += 500) {
      const { error } = await admin.from('notifications').insert(rows.slice(offset, offset + 500))
      if (error) throw error
    }

    const oauthToken = await accessToken()
    const fcmData: Record<string, string> = {
      action_route: actionRoute,
      ...(actionId ? { action_id: actionId } : {}),
    }
    let pushAttempts = 0
    const pushErrors: string[] = []

    if (targetType === 'all') {
      const topic = `teacher_${String(session.teacher_id).replaceAll('-', '')}`
      pushAttempts = 1
      try {
        await sendFcm(oauthToken, { topic }, title, body, fcmData)
      } catch (error) {
        pushErrors.push(String(error))
      }
    } else {
      const { data: tokens, error: tokenError } = await admin
        .from('student_fcm_tokens')
        .select('token')
        .eq('student_id', studentId!)
        .eq('is_active', true)
      if (tokenError) throw tokenError
      pushAttempts = tokens?.length ?? 0
      for (let offset = 0; offset < (tokens?.length ?? 0); offset += 50) {
        const batch = tokens!.slice(offset, offset + 50)
        const results = await Promise.allSettled(
          batch.map(({ token }) => sendFcm(oauthToken, { token }, title, body, fcmData)),
        )
        results.forEach((result) => {
          if (result.status === 'rejected') pushErrors.push(String(result.reason))
        })
      }
    }

    return json({
      success: true,
      stored_for: rows.length,
      push_attempts: pushAttempts,
      push_failures: pushErrors.length,
    })
  } catch (error) {
    console.error('send-notification failed', error)
    return json({ error: error instanceof Error ? error.message : String(error) }, 500)
  }
})
