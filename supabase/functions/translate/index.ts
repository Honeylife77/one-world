// supabase/functions/translate/index.ts
import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

async function sha256(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const hashBuffer = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(hashBuffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

async function fetchWithRetry(fn: () => Promise<string>, retries = 2): Promise<string> {
  let lastErr: unknown;
  for (let i = 0; i <= retries; i++) {
    try {
      return await fn();
    } catch (err) {
      lastErr = err;
      await new Promise((r) => setTimeout(r, 300 * (i + 1)));
    }
  }
  throw lastErr;
}

const googleTarget = (lang: string): string => {
  const normalized = String(lang || "auto").trim().toLowerCase().split(/[-_]/)[0];
  if (normalized === "zh") return "zh-CN";
  return normalized;
};

async function callTranslator(text: string, from: string, to: string): Promise<string> {
  const apiKey = Deno.env.get("GOOGLE_TRANSLATE_API_KEY");
  if (!apiKey) {
    throw new Error("GOOGLE_TRANSLATE_API_KEY is not configured");
  }

  const source = from.toLowerCase();
  const target = googleTarget(to);
  const response = await fetch(
    "https://translation.googleapis.com/language/translate/v2?key=" + encodeURIComponent(apiKey),
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        q: text,
        target,
        format: "text",
        ...(source && source !== "auto" ? { source: googleTarget(source) } : {}),
      }),
    },
  );

  const result = await response.json();
  const translated = result?.data?.translations?.[0]?.translatedText;
  if (!response.ok || typeof translated !== "string" || !translated) {
    throw new Error(result?.error?.message || "Google Cloud Translation failed");
  }
  return translated;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const { text, from = "auto", to = "ko" } = await req.json();
    if (!text || typeof text !== "string" || from === to) {
      return new Response(JSON.stringify({ translatedText: text, cached: false }), {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""
    );

    const cacheKey = await sha256(`google-v1|${from}|${to}|${text.trim()}`);

    // 1) 서버 공용 캐시 조회
    const { data: cachedRow } = await supabase
      .from("translation_cache")
      .select("translated_text")
      .eq("cache_key", cacheKey)
      .maybeSingle();

    if (cachedRow?.translated_text) {
      return new Response(
        JSON.stringify({ translatedText: cachedRow.translated_text, cached: true }),
        { headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // 2) 미등록 문장만 재시도 로직으로 번역
    const translatedText = await fetchWithRetry(() => callTranslator(text, from, to), 2);

    // 3) 공용 캐시 저장
    await supabase.from("translation_cache").upsert({
      cache_key: cacheKey,
      origin_lang: from,
      target_lang: to,
      source_text: text,
      translated_text: translatedText,
    });

    return new Response(JSON.stringify({ translatedText, cached: false }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});