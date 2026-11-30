import "jsr:@supabase/functions-js/edge-runtime.d.ts"
import { createClient } from "@supabase/supabase-js"

const supabaseUrl = Deno.env.get("SUPABASE_URL")!
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
const responseFields = "id,role,status_akun,group_id"
const uuidPattern = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i

Deno.serve(async (req) => {
  try {
    if (req.method === "OPTIONS") {
      return new Response("ok", { headers: cors() })
    }

    if (req.method !== "POST") {
      return json({ error: "Method not allowed" }, 405)
    }

    const authHeader = req.headers.get("Authorization") || ""
    const jwt = /^Bearer\s+(\S+)$/i.exec(authHeader)?.[1]

    if (!jwt) {
      return json({ error: "Missing Authorization header" }, 401)
    }

    // Verify caller JWT using admin client (service_role bypasses auth)
    const adminClient = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false },
    })

    const { data: { user: caller }, error: authErr } = await adminClient.auth.getUser(jwt)

    if (authErr || !caller) {
      return json({ error: "Unauthorized" }, 401)
    }

    const { data: profile, error: profileErr } = await adminClient
      .from("profiles")
      .select("role,status_akun")
      .eq("id", caller.id)
      .single()

    if (profileErr || profile?.role !== "super_admin" || profile?.status_akun !== "aktif") {
      return json({ error: "Forbidden: only super_admin can use this function" }, 403)
    }

    const rawBody = await req.text()
    let body
    try {
      body = JSON.parse(rawBody)
    } catch (_) {
      return json({ error: "Invalid JSON body" }, 400)
    }
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return json({ error: "Invalid request" }, 400)
    }

    const action = body._action || "create"

    if (action === "create") {
      return await handleCreate(body, adminClient)
    }

    if (action === "update") {
      return await handleUpdate(body, adminClient, caller.id)
    }

    return json({ error: "Unknown action" }, 400)
  } catch (_) {
    return json({ error: "Internal error" }, 500)
  }
})

async function handleCreate(body, adminClient) {
  const { email, password, nama, nim, prodi, kelas, angkatan, no_hp, role, group_id } = body

  if (typeof email !== "string" || !email.trim() || typeof password !== "string" || typeof nama !== "string" || !nama.trim() || !role) {
    return json({ error: "Missing required fields: email, password, nama, role" }, 400)
  }

  const validRoles = ["user", "admin", "super_admin"]
  if (!validRoles.includes(role)) {
    return json({ error: `Invalid role. Must be one of: ${validRoles.join(", ")}` }, 400)
  }

  if (password.length < 6) {
    return json({ error: "Password must be at least 6 characters" }, 400)
  }

  if (group_id && (typeof group_id !== "string" || !uuidPattern.test(group_id))) {
    return json({ error: "Invalid group" }, 400)
  }

  const { data: authUser, error: createErr } = await adminClient.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { nama },
  })

  if (createErr) {
    return json({ error: "Unable to create account" }, 400)
  }

  // Trigger handle_new_user sudah insert row ke profiles(id, nama, email).
  // Kita UPDATE row tersebut dengan data tambahan.
  const { data: newProfile, error: updateErr } = await adminClient
    .from("profiles")
    .update({
      nama,
      nim: nim || null,
      prodi: prodi || null,
      kelas: kelas || null,
      angkatan: angkatan || null,
      no_hp: no_hp || null,
      role,
      group_id: group_id || null,
      status_akun: "aktif",
    })
    .eq("id", authUser.user.id)
    .select(responseFields)
    .single()

  if (updateErr) {
    const { error: cleanupErr } = await adminClient.auth.admin.deleteUser(authUser.user.id)
    if (cleanupErr) {
      return json({ error: "Account creation outcome needs review" }, 503)
    }
    return json({ error: "Unable to set account profile" }, 400)
  }

  return json({ success: true, user_id: authUser.user.id, profile: newProfile })
}

async function handleUpdate(body, adminClient, callerId) {
  const { user_id, nama, nim, prodi, kelas, angkatan, no_hp, role, group_id, status_akun } = body

  if (typeof user_id !== "string" || !uuidPattern.test(user_id)) {
    return json({ error: "Missing required field: user_id" }, 400)
  }

  const payload = {}
  if (nama !== undefined) payload.nama = nama
  if (nim !== undefined) payload.nim = nim || null
  if (prodi !== undefined) payload.prodi = prodi || null
  if (kelas !== undefined) payload.kelas = kelas || null
  if (angkatan !== undefined) payload.angkatan = angkatan || null
  if (no_hp !== undefined) payload.no_hp = no_hp || null
  if (role !== undefined) {
    const validRoles = ["user", "admin", "super_admin"]
    if (!validRoles.includes(role)) {
      return json({ error: `Invalid role. Must be one of: ${validRoles.join(", ")}` }, 400)
    }
    payload.role = role
  }
  if (group_id !== undefined && group_id !== "") {
    if (group_id !== null && (typeof group_id !== "string" || !uuidPattern.test(group_id))) {
      return json({ error: "Invalid group" }, 400)
    }
    payload.group_id = group_id
  }
  if (status_akun !== undefined) {
    const validStatuses = ["pending", "aktif", "nonaktif"]
    if (!validStatuses.includes(status_akun)) {
      return json({ error: `Invalid status. Must be one of: ${validStatuses.join(", ")}` }, 400)
    }
    payload.status_akun = status_akun
  }

  if (user_id === callerId &&
      ((role !== undefined && role !== "super_admin") ||
       (status_akun !== undefined && status_akun !== "aktif"))) {
    return json({ error: "Cannot change access of current administrator" }, 409)
  }

  if (Object.keys(payload).length === 0) {
    return json({ error: "No fields to update" }, 400)
  }

  const { data: updatedProfile, error: updateErr } = await adminClient
    .from("profiles")
    .update(payload)
    .eq("id", user_id)
    .select(responseFields)
    .single()

  if (updateErr) {
    return json({ error: "Unable to update profile" }, 400)
  }

  return json({ success: true, profile: updatedProfile })
}

function json(data, status = 200) {
  return Response.json(data, { status, headers: cors() })
}

function cors() {
  const origin = "https://halaqah-chi.vercel.app"
  return {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info",
  }
}
