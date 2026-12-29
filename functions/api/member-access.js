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
      apikey: env.SUPABASE_SERVICE_ROLE_KEY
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

  if (request.method === "POST") {
    let body;
    try { body = await request.json(); } catch { return json({ error: "잘못된 요청입니다." }, 400); }

    // 공개 응답은 인증 여부만 제공하며 IP 주소와 IP 국가는 절대 반환하지 않습니다.
    if (body?.action === "public-status") {
      const ids = [...new Set((Array.isArray(body.user_ids) ? body.user_ids : [])
        .filter(id => typeof id === "string" && /^[0-9a-f-]{36}$/i.test(id)))].slice(0, 100);
      if (!ids.length) return json({ verified_user_ids: [] });

      const inFilter = encodeURIComponent("in.(" + ids.join(",") + ")");
      const [profilesResponse, accessResponse] = await Promise.all([
        fetch(env.SUPABASE_URL + "/rest/v1/profiles?id=" + inFilter + "&select=id,country_code", {
          headers: { apikey: env.SUPABASE_SERVICE_ROLE_KEY }
        }),
        fetch(env.SUPABASE_URL + "/rest/v1/member_access_private?user_id=" + inFilter + "&select=user_id,ip_country", {
          headers: { apikey: env.SUPABASE_SERVICE_ROLE_KEY }
        })
      ]);
      if (!profilesResponse.ok || !accessResponse.ok) {
        return json({ error: "인증 상태를 조회하지 못했습니다." }, 502);
      }
      const profiles = await profilesResponse.json();
      const accessRows = await accessResponse.json();
      const ipCountries = new Map(accessRows.map(row => [row.user_id, row.ip_country]));
      const verified_user_ids = profiles
        .filter(profile => profile.country_code && ipCountries.get(profile.id) === profile.country_code)
        .map(profile => profile.id);
      return json({ verified_user_ids });
    }

    const user = await supabaseUser(request, env);
    if (!user?.id) return json({ error: "로그인이 필요합니다." }, 401);
    if (body?.action !== "record") return json({ error: "지원하지 않는 요청입니다." }, 400);

    const ip = request.headers.get("CF-Connecting-IP");
    const rawCountry = String(request.cf?.country || request.headers.get("CF-IPCountry") || "").toUpperCase();
    const country = /^[A-Z]{2}$/.test(rawCountry) && rawCountry !== "XX" ? rawCountry : null;

    const response = await fetch(env.SUPABASE_URL + "/rest/v1/member_access_private", {
      method: "POST",
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY,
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
    const user = await supabaseUser(request, env);
    if (!user?.id) return json({ error: "로그인이 필요합니다." }, 401);
    if (!(await isAdmin(user.id, env))) return json({ error: "관리자 권한이 필요합니다." }, 403);
    const response = await fetch(env.SUPABASE_URL +
      "/rest/v1/member_access_private?select=user_id,last_ip,ip_country,last_seen_at", {
      headers: {
        apikey: env.SUPABASE_SERVICE_ROLE_KEY
      }
    });
    if (!response.ok) return json({ error: "회원 접속 정보를 조회하지 못했습니다." }, 502);
    return json({ records: await response.json() });
  }

  return json({ error: "허용되지 않은 요청입니다." }, 405);
}
