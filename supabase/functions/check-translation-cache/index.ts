import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function googleLang(lang: string): string {
  const value = String(lang || "").trim().toLowerCase();
  if (value === "zh") return "zh-CN";
  return value;
}

function similarity(a: string, b: string): number | null {
  const normalize = (value: string) =>
    Array.from(value.normalize("NFKC").toLowerCase().replace(/[^\p{L}\p{N}]/gu, ""));
  const left = normalize(a);
  const right = normalize(b);
  if (left.length < 8 || right.length < 8) return null;

  const grams = (chars: string[]) => {
    const counts = new Map<string, number>();
    for (let i = 0; i < chars.length - 1; i++) {
      const gram = chars[i] + chars[i + 1];
      counts.set(gram, (counts.get(gram) || 0) + 1);
    }
    return counts;
  };

  const x = grams(left);
  const y = grams(right);
  let overlap = 0;
  let totalX = 0;
  let totalY = 0;
  for (const count of x.values()) totalX += count;
  for (const count of y.values()) totalY += count;
  for (const [gram, count] of x) overlap += Math.min(count, y.get(gram) || 0);
  if (!totalX || !totalY) return 0;
  return (2 * overlap) / (totalX + totalY);
}

async function translateBack(
  text: string,
  sourceLang: string,
  targetLang: string,
  apiKey: string,
): Promise<string> {
  const response = await fetch(
    "https://translation.googleapis.com/language/translate/v2?key=" + encodeURIComponent(apiKey),
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        q: text,
        source: googleLang(sourceLang),
        target: googleLang(targetLang),
        format: "text",
      }),
    },
  );
  const result = await response.json();
  const translated = result?.data?.translations?.[0]?.translatedText;
  if (!response.ok || typeof translated !== "string" || !translated) {
    throw new Error(result?.error?.message || "Google 역번역에 실패했습니다.");
  }
  return translated;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "POST 요청만 허용됩니다." }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  try {
    const url = Deno.env.get("SUPABASE_URL") || "";
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") || "";
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    const googleKey = Deno.env.get("GOOGLE_TRANSLATE_API_KEY") || "";
    const authorization = req.headers.get("Authorization") || "";
    if (!authorization.startsWith("Bearer ")) {
      return new Response(JSON.stringify({ error: "로그인이 필요합니다." }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }
    if (!url || !anonKey || !serviceKey || !googleKey) {
      throw new Error("필수 서버 환경 변수가 설정되지 않았습니다.");
    }

    const authClient = createClient(url, anonKey, {
      global: { headers: { Authorization: authorization } },
    });
    const { data: authData, error: authError } = await authClient.auth.getUser();
    if (authError || !authData.user) {
      return new Response(JSON.stringify({ error: "로그인 정보를 확인할 수 없습니다." }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const adminClient = createClient(url, serviceKey);
    const { data: profile, error: profileError } = await adminClient
      .from("profiles")
      .select("is_admin")
      .eq("id", authData.user.id)
      .maybeSingle();
    if (profileError || profile?.is_admin !== true) {
      return new Response(JSON.stringify({ error: "관리자만 사용할 수 있는 기능입니다." }), {
        status: 403,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const body = await req.json().catch(() => ({}));
    const offset = Math.max(0, Math.min(1000000, Math.floor(Number(body.offset) || 0)));
    const limit = Math.max(1, Math.min(20, Math.floor(Number(body.limit) || 20)));

    const { data: rows, error: rowsError } = await adminClient
      .from("translation_cache")
      .select("cache_key, origin_lang, target_lang, source_text, translated_text")
      .order("created_at", { ascending: false })
      .range(offset, offset + limit);
    if (rowsError) throw rowsError;

    const batch = (rows || []).slice(0, limit);
    const hasMore = (rows || []).length > limit;
    const results = [];
    let apiCalls = 0;
    let inputCharacters = 0;

    for (const row of batch) {
      const sourceText = String(row.source_text || "");
      const translatedText = String(row.translated_text || "");
      const originLang = String(row.origin_lang || "").toLowerCase();
      const targetLang = String(row.target_lang || "").toLowerCase();

      if (!sourceText.trim() || !translatedText.trim() || !originLang || !targetLang ||
          originLang === "auto" || originLang === "und" || originLang === targetLang) {
        results.push({
          ...row,
          roundtrip_text: "",
          score: null,
          classification: "review",
          reason: "원문 언어 또는 번역문 정보가 부족해 역번역을 수행하지 못했습니다.",
        });
        continue;
      }

      try {
        apiCalls++;
        inputCharacters += Array.from(translatedText).length;
        const roundtrip = await translateBack(translatedText, targetLang, originLang, googleKey);
        const score = similarity(sourceText, roundtrip);
        let classification = "review";
        let reason = "역번역 유사도가 중간 범위입니다. 원문과 의미를 확인해 주세요.";
        if (score === null) {
          reason = "문장이 짧아 유사도를 신뢰하기 어렵습니다. 직접 확인해 주세요.";
        } else if (score < 0.18) {
          classification = "suspect";
          reason = "원문과 역번역의 문자 유사도가 매우 낮습니다. 오역 가능성을 확인해 주세요.";
        } else if (score >= 0.38) {
          classification = "ok";
          reason = "원문과 역번역의 문자 유사도가 비교적 높습니다. 다만 의미가 정확하다는 보장은 아닙니다.";
        }
        results.push({
          ...row,
          roundtrip_text: roundtrip,
          score,
          classification,
          reason,
        });
      } catch (error) {
        results.push({
          ...row,
          roundtrip_text: "",
          score: null,
          classification: "review",
          reason: "역번역 오류: " + (error instanceof Error ? error.message : String(error)),
        });
      }
    }

    return new Response(JSON.stringify({
      results,
      scanned: batch.length,
      has_more: hasMore,
      next_offset: offset + batch.length,
      api_calls: apiCalls,
      input_characters: inputCharacters,
    }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (error) {
    return new Response(JSON.stringify({ error: error instanceof Error ? error.message : String(error) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
