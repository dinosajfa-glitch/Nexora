-- NEXORA 2.0 — базовая схема Supabase/PostgreSQL
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null check (char_length(username) between 3 and 24),
  display_name text not null default '',
  bio text not null default '' check (char_length(bio) <= 300),
  avatar_url text,
  created_at timestamptz not null default now()
);

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now(),
  status text not null default 'published' check (status in ('published','hidden','removed'))
);
create index if not exists posts_created_at_idx on public.posts(created_at desc);

create table if not exists public.post_likes (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(post_id,user_id)
);

create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  author_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);

create table if not exists public.follows (
  follower_id uuid not null references public.profiles(id) on delete cascade,
  following_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(follower_id,following_id),
  check(follower_id <> following_id)
);

-- Баланс закрыт от прямого изменения клиентом. Начисления пойдут через отдельные RPC.
create table if not exists public.coin_accounts (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  balance bigint not null default 100 check(balance >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.coin_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  amount bigint not null check(amount <> 0),
  reason text not null,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  unique(user_id,idempotency_key)
);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare chosen text;
begin
  chosen := coalesce(nullif(new.raw_user_meta_data ->> 'username',''), 'user_' || left(replace(new.id::text,'-',''),10));
  insert into public.profiles(id,username,display_name)
  values(new.id, chosen, chosen)
  on conflict(id) do nothing;
  insert into public.coin_accounts(user_id,balance) values(new.id,100)
  on conflict(user_id) do nothing;
  return new;
end; $$;
drop trigger if exists on_auth_user_created_nexora on auth.users;
create trigger on_auth_user_created_nexora after insert on auth.users
for each row execute procedure public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.post_likes enable row level security;
alter table public.comments enable row level security;
alter table public.follows enable row level security;
alter table public.coin_accounts enable row level security;
alter table public.coin_transactions enable row level security;

create policy "profiles visible to everyone" on public.profiles for select using (true);
create policy "user updates own profile" on public.profiles for update to authenticated using (auth.uid()=id) with check (auth.uid()=id);
create policy "published posts visible" on public.posts for select using (status='published' or auth.uid()=author_id);
create policy "users create own posts" on public.posts for insert to authenticated with check (auth.uid()=author_id);
create policy "authors update own posts" on public.posts for update to authenticated using (auth.uid()=author_id) with check (auth.uid()=author_id);
create policy "authors delete own posts" on public.posts for delete to authenticated using (auth.uid()=author_id);
create policy "likes visible" on public.post_likes for select using (true);
create policy "users like as themselves" on public.post_likes for insert to authenticated with check (auth.uid()=user_id);
create policy "users remove own likes" on public.post_likes for delete to authenticated using (auth.uid()=user_id);
create policy "comments visible" on public.comments for select using (true);
create policy "users create own comments" on public.comments for insert to authenticated with check (auth.uid()=author_id);
create policy "users delete own comments" on public.comments for delete to authenticated using (auth.uid()=author_id);
create policy "follows visible" on public.follows for select using (true);
create policy "users follow as themselves" on public.follows for insert to authenticated with check (auth.uid()=follower_id);
create policy "users unfollow themselves" on public.follows for delete to authenticated using (auth.uid()=follower_id);
create policy "own coin account readable" on public.coin_accounts for select to authenticated using (auth.uid()=user_id);
create policy "own coin transactions readable" on public.coin_transactions for select to authenticated using (auth.uid()=user_id);
-- Намеренно нет INSERT/UPDATE/DELETE политик для coin_accounts и coin_transactions.
-- Никогда не помещайте service_role key в браузер.
