-- ONE WORLD: 최근 접속 IP 비공개 저장 테이블
-- Supabase SQL Editor에서 한 번만 실행하세요.
create table if not exists public.member_access_private (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_ip inet,
  ip_country char(2),
  last_seen_at timestamptz not null default now()
);

alter table public.member_access_private enable row level security;

-- 브라우저의 anon/authenticated 역할은 어떤 데이터도 읽거나 쓸 수 없습니다.
revoke all on table public.member_access_private from anon, authenticated;
grant all on table public.member_access_private to service_role;

comment on table public.member_access_private is
  'Private member access data. Latest IP only; no historical IP log.';
comment on column public.member_access_private.last_ip is
  'Most recent connecting IP address; visible to administrators only through the authenticated server endpoint.';
comment on column public.member_access_private.ip_country is
  'Country code inferred by Cloudflare; null when unavailable.';
