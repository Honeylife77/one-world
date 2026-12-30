// ONE WORLD: Google Cloud Translation for admin-managed welcome messages.
// Deploy as the Supabase Edge Function "translate-welcome".
// Keep GOOGLE_TRANSLATE_API_KEY in Supabase Edge Function Secrets only.
import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const TARGET_LANGUAGES = [
  { key: "en", target: "en" },
  { key: "ja", target: "ja" },
  { key: "zh", target: "zh-CN" },
  { key: "es", target: "es" },
  { key: "vi", target: "vi" },
  { key: "fr", target: "fr" },
  { key: "de", target: "de" },
  { key: "pt", target: "pt" },
  { key: "hi", target: "hi" },
  { key: "ar", target: "ar" },
  { key: "ru", target: "ru" },
  { key: "id", target: "id" },
  { key: "bn", target: "bn" },
  { key: "tr", target: "tr" },
  { key: "th", target: "th" },
  { key: "it", target: "it" },
  { key: "nl", target: "nl" },
  { key: "pl", target: "pl" },
  { key: "tl", target: "tl" },
];

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return jsonResponse({ error: "POST 요청만 허용됩니다." }, 405);

  try {
    const authorization = req.headers.get("Authorization") || "";
    const token = authorization.replace(/^Bearer\s+/i, "").trim();
    if (!token) return jsonResponse({ error: "로그인이 필요합니다." }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
    const publishableKeys = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") || "{}");
    const supabaseKey = Deno.env.get("SUPABASE_ANON_KEY") || publishableKeys.default;
    if (!supabaseUrl || !supabaseKey) {
      return jsonResponse({ error: "Supabase 인증 설정을 찾을 수 없습니다." }, 500);
    }

    const userClient = createClient(supabaseUrl, supabaseKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: userData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !userData.user) return jsonResponse({ error: "로그인 인증에 실패했습니다." }, 401);

    const { data: profile, error: profileError } = await userClient
      .from("profiles")
      .select("is_admin")
      .eq("id", userData.user.id)
      .maybeSingle();
    if (profileError || profile?.is_admin !== true) {
      return jsonResponse({ error: "관리자만 번역을 실행할 수 있습니다." }, 403);
    }

    const apiKey = Deno.env.get("GOOGLE_TRANSLATE_API_KEY");
    if (!apiKey) return jsonResponse({ error: "Google 번역 API 키가 서버에 설정되지 않았습니다." }, 503);

    const requestBody = await req.json();
    const sourceText = typeof requestBody?.text === "string" ? requestBody.text.trim() : "";
    if (!sourceText) return jsonResponse({ error: "번역할 한국어 문구를 입력해 주세요." }, 400);
    if (sourceText.length > 5000) return jsonResponse({ error: "문구는 5,000자 이내여야 합니다." }, 400);

    const translated = await Promise.all(TARGET_LANGUAGES.map(async ({ key, target }) => {
      const response = await fetch(
        "https://translation.googleapis.com/language/translate/v2?key=" + encodeURIComponent(apiKey),
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ q: sourceText, source: "ko", target, format: "text" }),
        },
      );
      const payload = await response.json();
      const result = payload?.data?.translations?.[0]?.translatedText;
      if (!response.ok || typeof result !== "string" || !result) {
        const reason = payload?.error?.message || "Google 번역 응답을 확인할 수 없습니다.";
        throw new Error(key + " 번역 실패: " + reason);
      }
      return [key, result] as const;
    }));

    const translations: Record<string, string> = { ko: sourceText };
    for (const [language, value] of translated) translations[language] = value;

    return jsonResponse({ translations, languageCount: Object.keys(translations).length });
  } catch (error) {
    console.error("translate-welcome error:", error);
    return jsonResponse({ error: error instanceof Error ? error.message : "번역 중 오류가 발생했습니다." }, 500);
  }
});
