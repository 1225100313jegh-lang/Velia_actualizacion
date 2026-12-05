import { createClient } from 'npm:@supabase/supabase-js@2'

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } })

const generatePin = () => {
  const bytes = crypto.getRandomValues(new Uint8Array(6))
  return Array.from(bytes, (byte) => String(byte % 10)).join('')
}

const internalEmail = (pin: string) => `adulto.${pin}@velia.app`

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (request.method !== 'POST') return json({ error: 'Método no permitido.' }, 405)

  const url = Deno.env.get('SUPABASE_URL')
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  const authorization = request.headers.get('Authorization')
  if (!url || !serviceKey || !authorization) return json({ error: 'Falta autenticación del servidor o sesión.' }, 401)

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } })
  const token = authorization.replace(/^Bearer\s+/i, '')
  const { data: authData, error: authError } = await admin.auth.getUser(token)
  if (authError || !authData.user) return json({ error: 'La sesión no es válida.' }, 401)

  const { data: actor, error: actorError } = await admin.from('profiles')
    .select('id, role, email, nombre').eq('id', authData.user.id).maybeSingle()
  if (actorError || !actor || !['family', 'admin'].includes(actor.role)) {
    return json({ error: 'Esta acción requiere una cuenta familiar.' }, 403)
  }

  let body: Record<string, unknown>
  try { body = await request.json() } catch { return json({ error: 'El cuerpo de la solicitud no es válido.' }, 400) }

  if (body.action === 'reset-pin') {
    const adultId = String(body.adultId ?? '')
    const { data: adult, error } = await admin.from('adults').select('*').eq('id', adultId).maybeSingle()
    if (error || !adult) return json({ error: 'No se encontró el perfil.' }, 404)
    if (actor.role !== 'admin' && adult.owner_uid !== actor.id) return json({ error: 'Solo el familiar principal puede renovar el PIN.' }, 403)
    const { data: oldCredentials } = await admin.from('adult_data').select('data')
      .eq('adult_id', adultId).eq('collection', 'private').eq('item_id', 'credentials').maybeSingle()

    for (let attempt = 0; attempt < 10; attempt++) {
      const pin = generatePin()
      const { data: created, error: createError } = await admin.auth.admin.createUser({
        email: internalEmail(pin), password: pin, email_confirm: true,
        user_metadata: { role: 'adult', adult_id: adultId },
      })
      if (createError?.message.toLowerCase().includes('already')) continue
      if (createError || !created.user) return json({ error: createError?.message ?? 'No se pudo crear el acceso.' }, 500)

      const profile = { id: created.user.id, email: internalEmail(pin), role: 'adult', nombre: adult.profile?.nombre ?? '', adult_id: adultId }
      const profileWrite = await admin.from('profiles').insert(profile)
      const adultWrite = await admin.from('adults').update({ adult_uid: created.user.id }).eq('id', adultId)
      const pinWrite = await admin.from('adult_data').upsert({
        adult_id: adultId, collection: 'private', item_id: 'credentials',
        data: { pin, loginEmail: internalEmail(pin), updatedAt: new Date().toISOString() },
      }, { onConflict: 'adult_id,collection,item_id' })
      if (profileWrite.error || adultWrite.error || pinWrite.error) {
        await admin.from('adults').update({ adult_uid: adult.adult_uid }).eq('id', adultId)
        if (oldCredentials) {
          await admin.from('adult_data').upsert({
            adult_id: adultId, collection: 'private', item_id: 'credentials', data: oldCredentials.data,
          }, { onConflict: 'adult_id,collection,item_id' })
        } else {
          await admin.from('adult_data').delete().eq('adult_id', adultId)
            .eq('collection', 'private').eq('item_id', 'credentials')
        }
        await admin.auth.admin.deleteUser(created.user.id)
        return json({ error: profileWrite.error?.message ?? adultWrite.error?.message ?? pinWrite.error?.message }, 500)
      }
      return json({ pin })
    }
    return json({ error: 'No se pudo generar un PIN único. Inténtalo de nuevo.' }, 500)
  }

  if (body.action !== 'create') return json({ error: 'Acción desconocida.' }, 400)
  const name = String(body.nombre ?? '').trim()
  if (!name) return json({ error: 'Escribe el nombre del adulto.' }, 400)
  const consent = body.consentimientoDatosSalud && typeof body.consentimientoDatosSalud === 'object'
    ? body.consentimientoDatosSalud as Record<string, unknown>
    : null
  const consentVersion = String(consent?.version ?? '')
  const consentSigner = String(consent?.firmante ?? '').trim()
  const consentCapacity = String(consent?.calidad ?? '')
  if (consent?.aceptado !== true || consentVersion !== 'velia-privacidad-v1' ||
      !consentSigner || !['titular', 'representante_autorizado'].includes(consentCapacity)) {
    return json({ error: 'Se requiere el consentimiento expreso para crear el perfil.' }, 400)
  }
  const consentRecord = {
    aceptado: true,
    version: consentVersion,
    firmante: consentSigner,
    calidad: consentCapacity,
    aceptadoPor: actor.id,
    aceptadoEn: new Date().toISOString(),
  }
  const { data: adult, error: adultError } = await admin.from('adults').insert({
    owner_uid: actor.id,
    adult_uid: actor.id,
    status: 'active',
    profile: {
      nombre: name,
      fechaNacimiento: body.fechaNacimiento ?? null,
      padecimientos: Array.isArray(body.padecimientos) ? body.padecimientos : [],
      alergias: Array.isArray(body.alergias) ? body.alergias : [],
      contactos: Array.isArray(body.contactos) ? body.contactos : [],
      consentimientoDatosSalud: consentRecord,
    },
  }).select().single()
  if (adultError || !adult) return json({ error: adultError?.message ?? 'No se pudo crear el perfil.' }, 500)

  for (let attempt = 0; attempt < 10; attempt++) {
    const pin = generatePin()
    const { data: created, error: createError } = await admin.auth.admin.createUser({
      email: internalEmail(pin), password: pin, email_confirm: true,
      user_metadata: { role: 'adult', adult_id: adult.id },
    })
    if (createError?.message.toLowerCase().includes('already')) continue
    if (createError || !created.user) {
      await admin.from('adults').delete().eq('id', adult.id)
      return json({ error: createError?.message ?? 'No se pudo crear el acceso del adulto.' }, 500)
    }

    const profileWrite = await admin.from('profiles').insert({
      id: created.user.id, email: internalEmail(pin), role: 'adult', nombre: name, adult_id: adult.id,
    })
    const adultWrite = await admin.from('adults').update({ adult_uid: created.user.id }).eq('id', adult.id)
    const ownerLink = await admin.from('adult_links').insert({ user_id: actor.id, adult_id: adult.id, role: 'owner' })
    const member = await admin.from('adult_data').insert({
      adult_id: adult.id, collection: 'members', item_id: actor.id,
      data: { uid: actor.id, role: 'owner', nombre: actor.nombre, email: actor.email },
    })
    const credentials = await admin.from('adult_data').insert({
      adult_id: adult.id, collection: 'private', item_id: 'credentials',
      data: { pin, loginEmail: internalEmail(pin) },
    })
    const phraseRows = Array.isArray(body.phrases) ? body.phrases.map((phrase, index) => ({
      adult_id: adult.id, collection: 'phrases', item_id: String(index).padStart(3, '0'), data: { texto: String(phrase) },
    })) : []
    const phrases = phraseRows.length ? await admin.from('adult_data').insert(phraseRows) : { error: null }
    const writeError = profileWrite.error ?? adultWrite.error ?? ownerLink.error ?? member.error ?? credentials.error ?? phrases.error
    if (writeError) {
      await admin.from('adults').delete().eq('id', adult.id)
      await admin.auth.admin.deleteUser(created.user.id)
      return json({ error: writeError.message }, 500)
    }

    const profile = {
      ...adult.profile,
      ownerUid: actor.id,
      adultUid: created.user.id,
      status: adult.status,
      consentimientoDatosSalud: consentRecord,
    }
    return json({ id: adult.id, pin, profile })
  }

  await admin.from('adults').delete().eq('id', adult.id)
  return json({ error: 'No se pudo generar un PIN único. Inténtalo de nuevo.' }, 500)
})
