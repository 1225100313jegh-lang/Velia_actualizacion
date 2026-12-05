import { randomBytes, randomUUID } from 'node:crypto'
import { readFile, writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'
import admin from 'firebase-admin'
import { createClient } from '@supabase/supabase-js'

const required = (name) => {
  const value = process.env[name]
  if (!value) throw new Error(`Falta la variable ${name}.`)
  return value
}

const supabaseUrl = required('SUPABASE_URL')
const serviceKey = required('SUPABASE_SERVICE_ROLE_KEY')
const serviceAccountPath = resolve(required('FIREBASE_SERVICE_ACCOUNT'))
const recoveryRedirect = process.env.SUPABASE_RECOVERY_REDIRECT ?? 'velia://reset-password'
const migrationMapPath = resolve('legacy-id-map.json')
const serviceAccount = JSON.parse(await readFile(serviceAccountPath, 'utf8'))

if (!admin.apps.length) {
  admin.initializeApp({ credential: admin.credential.cert(serviceAccount) })
}
const firestore = admin.firestore()
const supabase = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } })

const priorMap = await readFile(migrationMapPath, 'utf8').then(JSON.parse).catch(() => ({}))
const userIds = priorMap.users ?? {}
const adultIds = priorMap.adults ?? {}
const familyEmails = new Set()
const uidFor = (legacyUid) => {
  if (!legacyUid) return null
  userIds[legacyUid] ??= randomUUID()
  return userIds[legacyUid]
}
const adultIdFor = (legacyId) => {
  if (!legacyId) return null
  adultIds[legacyId] ??= randomUUID()
  return adultIds[legacyId]
}

function clean(value) {
  if (value == null) return null
  if (value instanceof admin.firestore.Timestamp) return value.toDate().toISOString()
  if (Array.isArray(value)) return value.map(clean)
  if (typeof value === 'object') {
    if (value.toDate && typeof value.toDate === 'function') return value.toDate().toISOString()
    return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, clean(item)]))
  }
  return value
}

function remapReferences(value, key = '') {
  if (Array.isArray(value)) return value.map((item) => remapReferences(item))
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.entries(value).map(([childKey, child]) => [childKey, remapReferences(child, childKey)]))
  }
  if (typeof value === 'string') {
    if (['uid', 'ownerUid', 'adultUid', 'redeemedBy', 'createdBy', 'updatedBy'].includes(key)) return uidFor(value)
    if (['adultId', 'adult_id'].includes(key)) return adultIdFor(value)
  }
  return value
}

async function authUsers() {
  const all = []
  let pageToken
  do {
    const page = await admin.auth().listUsers(1000, pageToken)
    all.push(...page.users)
    pageToken = page.pageToken
  } while (pageToken)
  return all
}

const [firebaseUsers, authRecords, adultSnapshots, invitationSnapshot] = await Promise.all([
  firestore.collection('users').get(),
  authUsers(),
  firestore.collection('adults').get(),
  firestore.collection('invitations').get(),
])
const profiles = new Map(firebaseUsers.docs.map((doc) => [doc.id, doc.data()]))
const adults = new Map(adultSnapshots.docs.map((doc) => [doc.id, doc.data()]))
const oldAuthByUid = new Map(authRecords.map((user) => [user.uid, user]))
const legacyEmailByUid = new Map()
const legacyUidByEmail = new Map()
const legacyPinByUid = new Map()
for (const [legacyUid, profile] of profiles) {
  const role = profile.role ?? 'family'
  const credentialDoc = role === 'adult' && profile.adultId
    ? await firestore.collection('adults').doc(profile.adultId).collection('private').doc('credentials').get()
    : null
  const pin = credentialDoc?.exists ? credentialDoc.data().pin : null
  if (role === 'adult') {
    if (!profile.adultId || pin == null) {
      throw new Error(`Falta el PIN o el perfil adulto vinculado para la cuenta Firebase ${legacyUid}.`)
    }
    legacyPinByUid.set(legacyUid, String(pin))
  }
  const email = (oldAuthByUid.get(legacyUid)?.email || profile.email || (pin ? `adulto.${pin}@velia.app` : '')).trim().toLowerCase()
  if (!email) throw new Error(`No encuentro correo o PIN para la cuenta Firebase ${legacyUid}.`)
  const duplicateUid = legacyUidByEmail.get(email)
  if (duplicateUid && duplicateUid !== legacyUid) {
    throw new Error(`El correo ${email} aparece en dos perfiles Firebase (${duplicateUid} y ${legacyUid}); resuelve el duplicado antes de migrar.`)
  }
  legacyEmailByUid.set(legacyUid, email)
  legacyUidByEmail.set(email, legacyUid)
}
const knownSupabaseUsers = new Map()
for (let page = 1; ; page++) {
  const { data, error } = await supabase.auth.admin.listUsers({ page, perPage: 1000 })
  if (error) throw error
  for (const user of data.users) if (user.email) knownSupabaseUsers.set(user.email.toLowerCase(), user)
  if (data.users.length < 1000) break
}

console.log(`Cuentas en Firestore: ${profiles.size}; perfiles adultos: ${adults.size}.`)
for (const [legacyUid, profile] of profiles) {
  const role = profile.role ?? 'family'
  const adult = profile.adultId ? adults.get(profile.adultId) : null
  const email = legacyEmailByUid.get(legacyUid)
  const pin = legacyPinByUid.get(legacyUid)
  if (role !== 'adult') familyEmails.add(email)

  let newUser = knownSupabaseUsers.get(email)
  if (!newUser) {
    const password = role === 'adult' ? pin : randomBytes(36).toString('base64url')
    const { data, error } = await supabase.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { migration_source: 'firebase', legacy_uid: legacyUid },
    })
    if (error) throw new Error(`No se pudo importar ${email}: ${error.message}`)
    newUser = data.user
    knownSupabaseUsers.set(email, newUser)
  }
  userIds[legacyUid] = newUser.id
  if (adult) adultIdFor(profile.adultId)
}

await writeFile(migrationMapPath, JSON.stringify({ users: userIds, adults: adultIds }, null, 2))

const profileRows = []
for (const [legacyUid, profile] of profiles) {
  const adultId = profile.adultId ? adultIdFor(profile.adultId) : null
  const email = legacyEmailByUid.get(legacyUid)
  const adultPin = profile.role === 'adult' && adultId
    ? (await firestore.collection('adults').doc(profile.adultId).collection('private').doc('credentials').get()).data()?.pin
    : null
  profileRows.push({
    id: uidFor(legacyUid),
    email: email || `adulto.${adultPin}@velia.app`,
    role: profile.role ?? 'family',
    nombre: profile.nombre ?? '',
    telefono: profile.telefono ?? '',
    parentesco: profile.parentesco ?? '',
    adult_id: null,
  })
}

const adultRows = []
for (const [legacyId, raw] of adults) {
  const profile = { ...clean(raw) }
  delete profile.ownerUid
  delete profile.adultUid
  delete profile.status
  delete profile.archivedAt
  adultRows.push({
    id: adultIdFor(legacyId),
    owner_uid: uidFor(raw.ownerUid),
    adult_uid: uidFor(raw.adultUid),
    profile,
    status: raw.status ?? 'active',
    archived_at: clean(raw.archivedAt),
  })
}

async function upsertBatches(table, rows, conflict) {
  for (let start = 0; start < rows.length; start += 250) {
    const { error } = await supabase.from(table).upsert(rows.slice(start, start + 250), { onConflict: conflict })
    if (error) throw new Error(`Error al importar ${table}: ${error.message}`)
  }
}

await upsertBatches('profiles', profileRows, 'id')
await upsertBatches('adults', adultRows, 'id')
for (const [legacyUid, profile] of profiles) {
  if (profile.role !== 'adult' || !profile.adultId) continue
  const row = profileRows.find((candidate) => candidate.id === uidFor(legacyUid))
  if (row) row.adult_id = adultIdFor(profile.adultId)
}
await upsertBatches('profiles', profileRows, 'id')

const linkRows = []
for (const [legacyUid] of profiles) {
  const links = await firestore.collection('users').doc(legacyUid).collection('adultLinks').get()
  for (const link of links.docs) {
    const row = link.data()
    linkRows.push({
      user_id: uidFor(legacyUid),
      adult_id: adultIdFor(row.adultId ?? link.id),
      role: row.role ?? (legacyUid === adults.get(link.id)?.ownerUid ? 'owner' : 'viewer'),
      invite_id: row.inviteId ?? null,
    })
  }
}
await upsertBatches('adult_links', linkRows, 'user_id,adult_id')

const invitationRows = invitationSnapshot.docs.map((doc) => {
  const row = doc.data()
  return {
    code: doc.id,
    adult_id: adultIdFor(row.adultId),
    owner_uid: uidFor(row.ownerUid),
    expires_at: clean(row.expiresAt),
    redeemed_by: uidFor(row.redeemedBy),
    redeemed_at: clean(row.redeemedAt),
    created_at: clean(row.createdAt),
  }
})
await upsertBatches('invitations', invitationRows, 'code')

const collectionNames = [
  'private', 'members', 'invites', 'routine', 'appointments', 'checkInSchedules',
  'checkIns', 'checkInState', 'phrases', 'rewards', 'history', 'accessibility',
]
const dataRows = []
for (const [legacyId] of adults) {
  for (const collection of collectionNames) {
    const documents = await firestore.collection('adults').doc(legacyId).collection(collection).get()
    for (const document of documents.docs) {
      const data = remapReferences(clean(document.data()) ?? {})
      const itemId = collection === 'members' ? uidFor(document.id) : document.id
      dataRows.push({ adult_id: adultIdFor(legacyId), collection, item_id: String(itemId), data })
    }
  }
}
await upsertBatches('adult_data', dataRows, 'adult_id,collection,item_id')

for (const email of familyEmails) {
  const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo: recoveryRedirect })
  if (error) console.warn(`No se pudo enviar el restablecimiento para ${email}: ${error.message}`)
}

console.log(`Migración terminada: ${profileRows.length} cuentas/perfiles, ${adultRows.length} adultos, ${linkRows.length} vínculos, ${invitationRows.length} invitaciones y ${dataRows.length} registros.`)
console.log(`Se solicitó cambio de contraseña por correo a ${familyEmails.size} cuentas familiares.`)
console.log(`Mapa de IDs privado guardado en ${migrationMapPath}; no lo subas al repositorio.`)
