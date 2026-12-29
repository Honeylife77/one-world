-- 댓글과 ASK THE WORLD 답변의 사진 첨부를 위한 컬럼
-- 기존 데이터는 빈 배열로 유지되며, 이미 컬럼이 있어도 안전하게 실행됩니다.
ALTER TABLE public.comments
  ADD COLUMN IF NOT EXISTS media_urls jsonb NOT NULL DEFAULT '[]'::jsonb;

ALTER TABLE public.answers
  ADD COLUMN IF NOT EXISTS media_urls jsonb NOT NULL DEFAULT '[]'::jsonb;
