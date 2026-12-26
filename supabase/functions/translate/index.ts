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

async function callTranslator(text: string, from: string, to: string): Promise<string> {
  const deeplKey = Deno.env.get("DEEPL_API_KEY");
  const openaiKey = Deno.env.get("OPENAI_API_KEY");

  // 1순위: DeepL API
  if (deeplKey) {
    const endpoint = deeplKey.endsWith(":fx")
      ? "https://api-free.deepl.com/v2/translate"
      : "https://api.deepl.com/v2/translate";
    const res = await fetch(endpoint, {
      method: "POST",
      headers: {
        Authorization: `DeepL-Auth-Key ${deeplKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        text: [text],
        target_lang: to.toUpperCase() === "EN" ? "EN-US" : to.toUpperCase(),
      }),
    });
    if (res.ok) {
      const json = await res.json();
      if (json.translations?.[0]?.text) return json.translations[0].text;
    }
  }

  // 2순위: OpenAI API
  if (openaiKey) {
    const res = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${openaiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model: "gpt-4o-mini",
        temperature: 0.2,
        messages: [
          {
            role: "system",
            content: `Translate naturally from ${from} to ${to}. Return ONLY the translated text without quotes or explanations.`,
          },
          { role: "user", content: text },
        ],
      }),
    });
    if (res.ok) {
      const json = await res.json();
      const out = json.choices?.[0]?.message?.content?.trim();
      if (out) return out;
    }
  }

  // 3순위: 기본 폴백 (MyMemory)
  const res = await fetch(
    `https://api.mymemory.translated.net/get?q=${encodeURIComponent(text)}&langpair=${from}|${to}`
  );
  const json = await res.json();
  const fallback = json?.responseData?.translatedText;
  if (!fallback || fallback.includes("MYMEMORY WARNING")) {
    throw new Error("Translation provider unavailable");
  }
  return fallback;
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

    const cacheKey = await sha256(`${from}|${to}|${text.trim()}`);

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