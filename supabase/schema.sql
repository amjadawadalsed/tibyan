-- قرآن كويست — قاعدة بيانات Supabase (شغّل الملف كاملًا مرة واحدة في SQL Editor)
-- يتطلب تفعيل Auth بالبريد (Email) وهو مفعّل افتراضيًا.

-- 1) اللاعبون
create table if not exists public.players(
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 2 and 20),
  avatar text not null check (avatar in ('🦁','🐪','🌙','⭐','🦅','🌴','🌿','🕌','📖','🐎')),
  tier int not null default 0 check (tier between 0 and 5),
  xp_total int not null default 0,
  state jsonb,
  created_at timestamptz default now()
);
alter table public.players enable row level security;
drop policy if exists "own select" on public.players;
drop policy if exists "own insert" on public.players;
drop policy if exists "own update" on public.players;
create policy "own select" on public.players for select using (auth.uid() = id);
create policy "own insert" on public.players for insert with check (auth.uid() = id);
create policy "own update" on public.players for update using (auth.uid() = id);
revoke all on public.players from anon, authenticated;
grant select on public.players to authenticated;
grant insert (id, name, avatar, state) on public.players to authenticated;
grant update (name, avatar, state) on public.players to authenticated;   -- المستوى والنقاط لا تُعدَّل من العميل

-- 2) مجموعات الدوري (لا وصول مباشر: عبر الدوال فقط)
create table if not exists public.league_groups(
  id bigserial primary key, week date not null, tier int not null);
create table if not exists public.league_members(
  group_id bigint not null references public.league_groups(id) on delete cascade,
  player_id uuid not null references public.players(id) on delete cascade,
  week date not null,
  week_xp int not null default 0,
  settled boolean not null default false,
  primary key (group_id, player_id),
  unique (player_id, week));
alter table public.league_groups enable row level security;
alter table public.league_members enable row level security;
revoke all on public.league_groups, public.league_members from anon, authenticated;

-- 3) دوال مساعدة
create or replace function public.cur_week() returns date language sql stable as
$$ select date_trunc('week', now() at time zone 'utc')::date $$;

-- منافسون افتراضيون ثابتون حسب (الأسبوع، المستوى) لإكمال المجموعة إلى 30
create or replace function public.bot_rows(p_week date, p_tier int, p_count int, p_frac float8)
returns table(name text, avatar text, week_xp int) language sql immutable as $$
  select (array['أحمد','محمد','عمر','علي','يوسف','إبراهيم','خالد','حسن','مصطفى','عثمان','بلال','سليمان','هاشم','طارق','زياد','فاطمة','عائشة','مريم','خديجة','آمنة','زينب','سارة','هدى','ليلى','أسماء','نور','رقية','إيمان','سمية','ريم','عبدالله','صلاح','ماهر','نادر','فيصل','حمزة','إسماعيل','موسى','رشا','أميرة'])
           [1 + ((abs(hashtext(p_week::text||'n'||p_tier)::bigint) + i*7) % 40)],
         (array['🦁','🐪','🌙','⭐','🦅','🌴','🌿','🕌','📖','🐎'])
           [1 + (abs(hashtext(p_week::text||'a'||p_tier||'x'||i)::bigint) % 10)],
         floor((120 + p_tier*70) * (0.25 + (abs(hashtext(p_week::text||'t'||p_tier||'x'||i)::bigint) % 1500) / 1000.0)
               * power(least(1, greatest(0, p_frac)), 0.7 + (abs(hashtext(p_week::text||'c'||p_tier||'x'||i)::bigint) % 800) / 1000.0))::int
  from generate_series(1, greatest(p_count, 0)) i
$$;

-- 4) الانضمام لمجموعة هذا الأسبوع (تُملأ المجموعة الأولى حتى 30 ثم تُفتح جديدة)
create or replace function public.join_league() returns bigint
language plpgsql security definer set search_path = public as $$
declare w date := cur_week(); t int; g bigint; me uuid := auth.uid();
begin
  if me is null then raise exception 'auth required'; end if;
  select m.group_id into g from league_members m where m.player_id = me and m.week = w;
  if g is not null then return g; end if;
  select p.tier into t from players p where p.id = me;
  if t is null then raise exception 'profile required'; end if;
  select lg.id into g from league_groups lg
   where lg.week = w and lg.tier = t
     and (select count(*) from league_members m where m.group_id = lg.id) < 30
   order by lg.id limit 1;
  if g is null then insert into league_groups(week, tier) values (w, t) returning id into g; end if;
  insert into league_members(group_id, player_id, week) values (g, me, w) on conflict do nothing;
  return g;
end $$;

-- 5) إضافة نقاط الأسبوع (حدّ أقصى 40 للمرة الواحدة)
create or replace function public.add_week_xp(delta int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'auth required'; end if;
  if delta < 1 or delta > 40 then raise exception 'bad delta'; end if;
  perform join_league();
  update league_members set week_xp = week_xp + delta where player_id = auth.uid() and week = cur_week();
  update players set xp_total = xp_total + delta where id = auth.uid();
end $$;

-- 6) لوحة الدوري لهذا الأسبوع
create or replace function public.league_board()
returns table(name text, avatar text, week_xp int, me boolean, bot boolean, tier int, week date, rk int)
language plpgsql security definer set search_path = public as $$
declare g bigint; w date := cur_week(); t int; n int; fr float8;
begin
  g := join_league();
  select p.tier into t from players p where p.id = auth.uid();
  select count(*) into n from league_members m where m.group_id = g;
  fr := least(1, extract(epoch from (now() - w::timestamptz)) / 604800.0);
  return query
  with x as (
    select p.name as nm, p.avatar as av, m.week_xp as xp, (p.id = auth.uid()) as isme, false as isbot
      from league_members m join players p on p.id = m.player_id where m.group_id = g
    union all
    select b.name, b.avatar, b.week_xp, false, true from bot_rows(w, t, 30 - n, fr) b)
  select x.nm, x.av, x.xp, x.isme, x.isbot, t, w,
         (row_number() over (order by x.xp desc, x.isme, x.nm))::int
    from x order by 8;
end $$;

-- 7) تسوية الأسبوع الماضي: أول 10 يترقّون، من المركز 26 يهبطون
create or replace function public.settle_last_week() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); r record; n int; t int; k int; nt int;
begin
  if me is null then raise exception 'auth required'; end if;
  select m.group_id, m.week into r from league_members m
   where m.player_id = me and m.week < cur_week() and not m.settled order by m.week desc limit 1;
  if not found then return null; end if;
  select lg.tier into t from league_groups lg where lg.id = r.group_id;
  select count(*) into n from league_members m where m.group_id = r.group_id;
  select z.rk into k from (
    select x.pid, (row_number() over (order by x.xp desc, x.isme, x.nm))::int as rk from (
      select m.player_id as pid, m.week_xp as xp, (m.player_id = me) as isme, p.name as nm
        from league_members m join players p on p.id = m.player_id where m.group_id = r.group_id
      union all
      select null::uuid, b.week_xp, false, b.name from bot_rows(r.week, t, 30 - n, 1) b) x) z
   where z.pid = me;
  nt := t;
  if k <= 10 then nt := least(5, t + 1); elsif k > 25 then nt := greatest(0, t - 1); end if;
  update players set tier = nt where id = me;
  update league_members set settled = true where player_id = me and week < cur_week();
  return jsonb_build_object('rank', k, 'from', t, 'to', nt, 'week', r.week);
end $$;

revoke all on function public.join_league(), public.add_week_xp(int), public.league_board(), public.settle_last_week() from public, anon;
grant execute on function public.join_league(), public.add_week_xp(int), public.league_board(), public.settle_last_week() to authenticated;
