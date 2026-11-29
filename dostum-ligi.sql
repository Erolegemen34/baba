-- Dostum Ligi v2: Supabase SQL Editor'de çalıştırılır. Tekrar çalıştırmak güvenlidir, mevcut lig ve üyeler korunur.
-- Tablolara dışarıdan erişim YOKTUR; her şey aşağıdaki dl_* fonksiyonlarından geçer:
--  * her cihazın gizli kodu vardır (veritabanında sadece özeti durur), başkası adına işlem yapılamaz
--  * maç saati telefondan değil sitedeki veri.json'dan alınır, başlamış maça tahmin girilemez
--  * lig tablosunu sadece o ligin üyesi görür; başkasının tahmini maç başlamadan görünmez
begin;
create extension if not exists http with schema extensions;

create table if not exists public.ligler (
  kod text primary key check (char_length(kod) between 4 and 8),
  ad text not null check (char_length(ad) <= 24), olusturan text, created_at timestamptz default now());
create table if not exists public.uyeler (
  lig text not null references public.ligler(kod) on delete cascade,
  oyuncu text not null check (char_length(oyuncu) <= 24),
  ad text not null check (char_length(ad) <= 18), created_at timestamptz default now(), primary key (lig, oyuncu));
create table if not exists public.tahminler (
  oyuncu text not null check (char_length(oyuncu) <= 24),
  mac text not null check (char_length(mac) <= 24),
  secim text not null check (secim in ('1','X','2')),
  ko timestamptz not null, created_at timestamptz default now(), primary key (oyuncu, mac));
alter table public.ligler enable row level security;
alter table public.uyeler enable row level security;
alter table public.tahminler enable row level security;

drop policy if exists "ligler oku" on public.ligler;
drop policy if exists "ligler ekle" on public.ligler;
drop policy if exists "uyeler oku" on public.uyeler;
drop policy if exists "uyeler ekle" on public.uyeler;
drop policy if exists "uyeler guncelle" on public.uyeler;
drop policy if exists "tahmin oku" on public.tahminler;
drop policy if exists "tahmin ekle" on public.tahminler;
drop policy if exists "tahmin guncelle" on public.tahminler;
drop policy if exists "tahmin sil" on public.tahminler;
revoke all on public.ligler, public.uyeler, public.tahminler from public, anon, authenticated;

create schema if not exists gizli;
revoke all on schema gizli from public, anon, authenticated;
create table if not exists gizli.oyuncular (id text primary key, ozet text not null, created_at timestamptz default now());
create table if not exists gizli.maclar (mac text primary key, ko timestamptz not null, st text not null);
create table if not exists gizli.durum (id int primary key, son timestamptz not null);
alter table gizli.oyuncular enable row level security;
alter table gizli.maclar enable row level security;
alter table gizli.durum enable row level security;
insert into gizli.durum values (1, 'epoch') on conflict do nothing;

create or replace function gizli.kimlik(p_oyuncu text, p_sir text) returns void language plpgsql set search_path = '' as $f$
declare o text := encode(sha256(convert_to(p_sir, 'UTF8')), 'hex'); v text;
begin
  if p_oyuncu is null or p_oyuncu !~ '^[a-z0-9]{6,24}$' or p_sir is null or p_sir !~ '^[a-f0-9]{32,64}$' then raise exception 'kimlik'; end if;
  insert into gizli.oyuncular(id, ozet) values (p_oyuncu, o) on conflict (id) do nothing;
  select ozet into v from gizli.oyuncular where id = p_oyuncu;
  if v is distinct from o then raise exception 'kimlik'; end if;
end $f$;

create or replace function gizli.tazele() returns void language plpgsql set search_path = '' as $f$
declare s timestamptz; r record;
begin
  select son into s from gizli.durum where id = 1 for update skip locked;
  if not found or s > now() - interval '15 minutes' then return; end if;
  update gizli.durum set son = now() where id = 1;
  begin
    perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '4000');
    select h.status, h.content into r from extensions.http_get('https://erolegemen34.github.io/baba/veri.json') h;
    if r.status = 200 then
      insert into gizli.maclar(mac, ko, st)
        select distinct on (f->>'id') f->>'id', to_timestamp((f->>'ts')::bigint), f->>'st' from jsonb_array_elements((r.content::jsonb)->'fixtures') f
        on conflict (mac) do update set ko = excluded.ko, st = excluded.st;
    end if;
  exception when others then raise warning 'mac listesi alinamadi: %', sqlerrm;
  end;
end $f$;

create or replace function public.dl_katil(p_oyuncu text, p_sir text, p_takma text, p_kod text) returns text
language plpgsql security definer set search_path = '' as $f$
declare a text; t text := left(btrim(p_takma), 18);
begin
  perform gizli.kimlik(p_oyuncu, p_sir);
  if coalesce(t, '') = '' then raise exception 'ad'; end if;
  select ad into a from public.ligler where kod = p_kod for update;
  if not found then raise exception 'yok'; end if;
  if not exists (select 1 from public.uyeler where lig = p_kod and oyuncu = p_oyuncu) and (select count(*) from public.uyeler where lig = p_kod) >= 50 then raise exception 'dolu'; end if;
  insert into public.uyeler(lig, oyuncu, ad) values (p_kod, p_oyuncu, t) on conflict (lig, oyuncu) do update set ad = excluded.ad;
  return a;
end $f$;

create or replace function public.dl_kur(p_oyuncu text, p_sir text, p_takma text, p_ad text) returns text
language plpgsql security definer set search_path = '' as $f$
declare k text := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
begin
  perform gizli.kimlik(p_oyuncu, p_sir);
  if (select count(*) from public.ligler where olusturan = p_oyuncu) >= 5 then raise exception 'cok'; end if;
  insert into public.ligler(kod, ad, olusturan) values (k, coalesce(nullif(left(btrim(p_ad), 24), ''), 'Dostum Ligi'), p_oyuncu);
  perform public.dl_katil(p_oyuncu, p_sir, p_takma, k);
  return k;
end $f$;

create or replace function public.dl_tahmin(p_oyuncu text, p_sir text, p_mac text, p_secim text) returns void
language plpgsql security definer set search_path = '' as $f$
declare m record;
begin
  perform gizli.kimlik(p_oyuncu, p_sir);
  if not exists (select 1 from public.uyeler where oyuncu = p_oyuncu) then raise exception 'uye'; end if;
  perform gizli.tazele();
  select ko, st into m from gizli.maclar where mac = p_mac;
  if not found then raise exception 'mac'; end if;
  if m.ko <= now() or m.st not in ('NS', 'TBD') then raise exception 'basladi'; end if;
  if p_secim is null then delete from public.tahminler where oyuncu = p_oyuncu and mac = p_mac;
  else insert into public.tahminler(oyuncu, mac, secim, ko) values (p_oyuncu, p_mac, p_secim, m.ko)
    on conflict (oyuncu, mac) do update set secim = excluded.secim, ko = excluded.ko;
  end if;
end $f$;

create or replace function public.dl_tablo(p_oyuncu text, p_sir text, p_kod text) returns jsonb
language plpgsql security definer set search_path = '' as $f$
begin
  perform gizli.kimlik(p_oyuncu, p_sir);
  if not exists (select 1 from public.uyeler where lig = p_kod and oyuncu = p_oyuncu) then raise exception 'uye'; end if;
  return jsonb_build_object('ad', (select ad from public.ligler where kod = p_kod), 'uyeler', (
    select jsonb_agg(jsonb_build_object('ad', u.ad, 'ben', u.oyuncu = p_oyuncu, 'secim', coalesce((
      select jsonb_object_agg(t.mac, t.secim) from public.tahminler t left join gizli.maclar g on g.mac = t.mac
      where t.oyuncu = u.oyuncu and (u.oyuncu = p_oyuncu or coalesce(g.ko, t.ko) <= now())), '{}'::jsonb)))
    from public.uyeler u where u.lig = p_kod));
end $f$;

revoke all on all tables in schema gizli from public, anon, authenticated;
revoke all on all functions in schema gizli from public, anon, authenticated;
revoke all on function public.dl_katil(text,text,text,text), public.dl_kur(text,text,text,text), public.dl_tahmin(text,text,text,text), public.dl_tablo(text,text,text) from public;
grant execute on function public.dl_katil(text,text,text,text), public.dl_kur(text,text,text,text), public.dl_tahmin(text,text,text,text), public.dl_tablo(text,text,text) to anon, authenticated;
-- http uzantısı dışarıdan çağrılamaz (yalnızca public şeması API'ye açıktır)
commit;
