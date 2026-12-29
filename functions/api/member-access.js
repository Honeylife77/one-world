function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" }
  });
}

function getBearer(request) {
  const value = request.headers.get("Authorization") || "";
  return value.startsWith("Bearer ") ? value.slice(7) : "";
}

async function supabaseUser(request, env) {
  const token = getBearer(request);
  if (!token) return null;
  const response = await fetch(env.SUPABASE_URL + "/auth/v1/user", {
    headers: { apikey: env.SUPABASE_ANON_KEY, Authorization: "Bearer " + token }
  });
  if (!response.ok) return null;
  return await response.json();
}

async function isAdmin(userId, env) {
  const url = env.SUPABASE_URL + "/rest/v1/profiles?id=eq." +
    encodeURIComponent(userId) + "&select=is_admin&limit=1";
  const response = await fetch(url, {
    headers: {
      apikey: env.SUPABASE_SERVICE_ROLE_KEY,
      Authorization: "Bearer " + env.SUPABASE_SERVICE_ROLE_KEY
    }
  });
  if (!response.ok) return false;
  const rows = await response.json();
  return rows?.[0]?.is_admin === true;
}

export async function onRequest(context) {
  const { request, env } = context;
  if (!env.SUPABASE_URL || !env.SUPABASE_ANON_KEY || !env.SUPABASE_SERVICE_ROLE_KEY) {
    return json({ error: "서버 환경변수가 설정되지 않았습니다." }, 503);
  }

  const user = await supabaseUser(request, env);
  if (!user?.id) return json({ error: "로그인이 필요합니다." }, 401);

  if (request.method === "POST") {
    let body;
    try { body = await request.json(); } catch { return json({ error: "잘못된 요청입니다." }, 400); }
    if (body?.action !== "record") return json({ error: "지원하지 않는 요청입니다." }, 400);

    const ip = request.headers.get("CF-Connecting-IP");
    const rawCountry = String(request.cf?.country || request.headers.get("CF-IPCountry") || "").toUpperCase();
    const country = /^[A-Z]{2}$/.test(rawCountry) && rawCountry !== "XX" ? rawCountry : null;

    const response = await fetch(env.SUPABASE_URL + "/rest/v1/member_access_private", {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY,
        Authorization: "Bearer " + env.SUPABASE_SERVICE_ROLE_KEY,
        "Content-Type": "application/json",
        Prefer: "resolution=merge-duplicates,return=minimal"
      },
      body: JSON.stringify({
        user_id: user.id,
        last_ip: ip || null,
        ip_country: country,
        last_seen_at: new Date().toISOString()
      })
    });
    if (!response.ok) return json({ error: "접속 정보를 저장하지 못했습니다." }, 502);
    return json({ success: true });
  }

  if (request.method === "GET") {
    if (!(await isAdmin(user.id, env))) return json({ error: "관리자 권한이 필요합니다." }, 403);
    const response = await fetch(env.SUPABASE_URL +
      "/rest/v1/member_access_private?select=user_id,last_ip,ip_country,last_seen_at", {
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY,
        Authorization: "Bearer " + env.SUPABASE_SERVICE_ROLE_KEY
      }
    });
    if (!response.ok) return json({ error: "회원 접속 정보를 조회하지 못했습니다." }, 502);
    return json({ records: await response.json() });
  }

  return json({ error: "허용되지 않은 요청입니다." }, 405);
}
