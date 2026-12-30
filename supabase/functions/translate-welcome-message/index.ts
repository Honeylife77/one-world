// Translate the automatic ONE WORLD welcome DM at read time.
import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const supported = new Set(["ko","en","ja","zh","es","vi","fr","de","pt","hi","ar","ru","id","bn","tr","th","it","nl","pl","tl"]);
const googleTarget = (lang: string) => lang === "zh" ? "zh-CN" : lang;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "POST 요청만 허용됩니다." }, 405);
  try {
    const authorization = req.headers.get("Authorization") || "";
    const token = authorization.replace(/^Bearer\s+/i, "").trim();
    if (!token) return json({ error: "로그인이 필요합니다." }, 401);

    const url = Deno.env.get("SUPABASE_URL") || "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") || JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") || "{}").default;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    if (!url || !anon || !serviceKey) return json({ error: "Supabase 서버 설정이 누락되었습니다." }, 503);

    const userClient = createClient(url, anon, { global: { headers: { Authorization: authorization } }, auth: { persistSession: false, autoRefreshToken: false } });
    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return json({ error: "로그인 인증에 실패했습니다." }, 401);

    const body = await req.json();
    const messageId = String(body?.message_id || "");
    const target = String(body?.target_lang || "").toLowerCase();
    if (!messageId || !supported.has(target)) return json({ error: "쪽지 또는 번역 언어가 올바르지 않습니다." }, 400);

    const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: delivery, error: deliveryError } = await admin
      .from("welcome_message_deliveries").select("message_id")
      .eq("user_id", authData.user.id).eq("message_id", messageId).maybeSingle();
    if (deliveryError) throw deliveryError;
    if (!delivery) return json({ isWelcome: false });

    const { data: message, error: messageError } = await admin
      .from("direct_messages").select("body, recipient_id")
      .eq("id", messageId).eq("recipient_id", authData.user.id).maybeSingle();
    if (messageError) throw messageError;
    if (!message?.body) return json({ isWelcome: false });

    const { data: settings, error: settingsError } = await admin
      .from("welcome_message_settings").select("translations")
      .eq("id", true).maybeSingle();
    if (settingsError) throw settingsError;

    const translations = settings?.translations || {};
    const source = String(message.body);
    const sourceLang = Object.keys(translations).find((lang) => translations[lang] === source);
    if (sourceLang === target) return json({ isWelcome: true, translatedText: source, sourceLang });

    if (sourceLang && typeof translations[target] === "string" && translations[target]) {
      return json({ isWelcome: true, translatedText: translations[target], sourceLang });
    }

    const apiKey = Deno.env.get("GOOGLE_TRANSLATE_API_KEY");
    if (!apiKey) return json({ error: "Google 번역 API 키가 서버에 설정되지 않았습니다." }, 503);
    const response = await fetch("https://translation.googleapis.com/language/translate/v2?key=" + encodeURIComponent(apiKey), {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ q: source, target: googleTarget(target), format: "text", ...(sourceLang ? { source: googleTarget(sourceLang) } : {}) }),
    });
    const result = await response.json();
    const translatedText = result?.data?.translations?.[0]?.translatedText;
    if (!response.ok || typeof translatedText !== "string" || !translatedText) {
      throw new Error(result?.error?.message || "Google 번역에 실패했습니다.");
    }
    return json({ isWelcome: true, translatedText, sourceLang: sourceLang || "auto" });
  } catch (error) {
    console.error("translate-welcome-message:", error);
    return json({ error: String(error?.message || error) }, 500);
  }
});
