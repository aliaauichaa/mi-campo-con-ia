// Edge Function: invite-user
// Invita (o re-invita) a un email. Permite N invitaciones al mismo email.
//
// QUIÉN PUEDE INVITAR: cualquier usuario autenticado (no requiere ser admin).
// Esto permite que cada usuario invite a sus propios trabajadores/proveedores.
//
// Lógica:
//   1) Si el email NO existe → auth.admin.inviteUserByEmail → manda template INVITE
//   2) Si el email YA existe → POST /auth/v1/recover → manda template RECOVERY
//
// Ambos templates están configurados en español. La metadata guarda
// invited_by_user_id para que las RLS de tu BD puedan filtrar quién invitó a quién.

import { createClient } from 'jsr:@supabase/supabase-js@2'

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } })

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS })

  try {
    const userJwt = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim()
    if (!userJwt) return json({ ok: false, error: 'missing_authorization' }, 401)

    const SUPABASE_URL = Deno.env.get('SUPABASE_URL') || 'http://kong:8000'
    const SERVICE_ROLE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || ''
    const ANON = Deno.env.get('SUPABASE_ANON_KEY') || ''
    if (!SERVICE_ROLE || !ANON) return json({ ok: false, error: 'function_misconfigured' }, 500)

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE, {
      auth: { persistSession: false, autoRefreshToken: false },
    })

    // 1) Validar que el JWT es de un usuario autenticado válido
    const { data: { user }, error: uErr } = await admin.auth.getUser(userJwt)
    if (uErr || !user) return json({ ok: false, error: 'invalid_token' }, 401)

    const callerEmail = (user.email || '').toLowerCase().trim()
    const callerName = String(user.user_metadata?.name || callerEmail.split('@')[0] || 'Mi Campo')

    // 2) Body
    const body = await req.json().catch(() => ({}))
    const invitee = String(body.email || '').toLowerCase().trim()
    if (!invitee || !invitee.includes('@')) return json({ ok: false, error: 'invalid_email' }, 400)

    // Prevenir auto-invitación
    if (invitee === callerEmail) {
      return json({ ok: false, error: 'no_te_puedes_invitar_a_ti_mismo' }, 400)
    }

    const metadata = {
      invited_name: String(body.name || ''),
      invited_by: String(body.inviter || callerName),
      invited_by_user_id: user.id,
      invited_by_email: callerEmail,
      invited_role: String(body.role || 'usuario'),
      invited_at: new Date().toISOString(),
    }
    const redirectTo = String(body.redirectTo || 'https://www.micampoconia.com/?invite=1')

    // 3) Intento 1: invitar via Admin API (manda template INVITE)
    const { data: invData, error: invErr } = await admin.auth.admin.inviteUserByEmail(invitee, {
      data: metadata,
      redirectTo,
    })

    if (!invErr) {
      return json({ ok: true, via: 'invite', user_id: invData?.user?.id })
    }

    // 4) Si el usuario ya estaba registrado, mandamos email de RECOVERY que SÍ envía.
    //    (admin.generateLink solo genera el link, no manda email — por eso fallaba antes.)
    const userExists =
      invErr.status === 422 ||
      /already|registered|exists/i.test(invErr.message || '')

    if (userExists) {
      console.log('[invite-user] user exists, sending recovery to', invitee)
      const recRes = await fetch(`${SUPABASE_URL}/auth/v1/recover`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'apikey': ANON,
        },
        body: JSON.stringify({ email: invitee, gotrue_meta_security: { captcha_token: '' } }),
      })

      if (recRes.status === 200 || recRes.status === 204) {
        return json({ ok: true, via: 'recovery' })
      }
      if (recRes.status === 429) {
        return json({ ok: false, rate_limited: true, error: 'rate_limit' }, 429)
      }
      let recBody: any = {}
      try { recBody = await recRes.json() } catch (_) {}
      console.error('[invite-user] /recover failed:', recRes.status, recBody)
      return json({ ok: false, error: recBody.msg || recBody.error_description || ('recover HTTP ' + recRes.status) }, 500)
    }

    const is429 = invErr.status === 429 || /429|rate.?limit|too many/i.test(invErr.message || '')
    return json({ ok: false, rate_limited: is429, error: invErr.message }, is429 ? 429 : 500)
  } catch (e) {
    console.error('[invite-user] crashed:', e)
    return json({ ok: false, error: (e as Error).message || String(e) }, 500)
  }
})
