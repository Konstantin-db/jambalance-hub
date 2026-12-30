create function public.kb_active() returns boolean language sql stable security definer set search_path='' as $$ select exists(select from public.profiles where id=auth.uid() and is_active) $$;
create function public.kb_editor() returns boolean language sql stable set search_path='' as $$ select public.kb_active() and auth.uid() in ('ca686df0-517d-4b78-96e5-5f1f406c03c1','51dcea57-7cca-48bd-94fc-88ccbd7d56b7') $$;
create table public.kb_docs(id bigint primary key, stage text not null check(stage in ('draft','live','archive')), body jsonb not null, rev int not null default 1, changed timestamptz default now());
create table public.kb_work(id bigint primary key references public.kb_docs on delete cascade,body jsonb not null,rev int not null default 1);
create table public.kb_preferences(owner uuid primary key default auth.uid(), prefs jsonb not null);
alter table public.kb_docs enable row level security;
alter table public.kb_work enable row level security;
alter table public.kb_preferences enable row level security;
revoke all on public.kb_docs,public.kb_work,public.kb_preferences from public,anon,authenticated;
grant select on public.kb_docs,public.kb_work to authenticated;
grant select,insert,update on public.kb_preferences to authenticated;
create policy kb_read on public.kb_docs for select to authenticated using ((stage='live' and public.kb_active()) or public.kb_editor());
create policy kb_drafts on public.kb_work for select to authenticated using(public.kb_editor());
create policy kb_personal on public.kb_preferences to authenticated using(owner=auth.uid() and public.kb_active()) with check(owner=auth.uid() and public.kb_active());
create function public.kb_change(k bigint, action text, payload jsonb, version int) returns int language plpgsql security definer set search_path=public,pg_temp as $$
declare s text; v int;
begin
if not public.kb_editor() then raise exception 'Нет доступа'; end if;
if version=0 and action='save' then insert into public.kb_docs(id,stage,body) values(k,'draft',payload);return 1;end if;
select stage,rev into s,v from public.kb_docs where id=k for update;
if v is distinct from version or s is null then raise exception 'Запись изменилась. Обновите страницу';end if;
if action='delete' and s='archive' then delete from public.kb_docs where id=k;return 0;
elsif action='save' and s='live' then
insert into public.kb_work values(k,payload,v+1) on conflict(id) do update set body=excluded.body,rev=excluded.rev;
update public.kb_docs set rev=v+1 where id=k;
elsif action='archive' and s<>'archive' then update public.kb_docs set stage='archive',rev=v+1 where id=k;
elsif action='restore' and s='archive' then update public.kb_docs set stage='draft',body=coalesce((select body from public.kb_work where id=k),body),rev=v+1 where id=k;delete from public.kb_work where id=k;
elsif (action='save' and s='draft') or (action='publish' and s<>'archive' and length(trim(payload->>'name'))>0 and jsonb_array_length(payload->'dirs')>0) then
update public.kb_docs set body=payload,stage=case when action='publish' then 'live' else 'draft' end,rev=v+1,changed=now() where id=k;delete from public.kb_work where id=k;
else raise exception 'Недопустимое действие';end if;
return v+1;end $$;
revoke execute on function public.kb_change from public,anon;
grant execute on function public.kb_change to authenticated;
insert into storage.buckets(id,name,public) values('kb-assets','kb-assets',false);
create policy kb_upload on storage.objects for insert to authenticated with check(bucket_id='kb-assets' and public.kb_editor());
create policy kb_view on storage.objects for select to authenticated using(bucket_id='kb-assets' and (public.kb_editor() or exists(select from public.kb_docs d where d.stage='live' and d.body->'blocks' @> jsonb_build_array(jsonb_build_object('key',storage.objects.name)))));
create table public.kb_sources(n int primary key, source text not null, path text not null);
alter table public.kb_sources enable row level security;
revoke all on public.kb_sources from public,anon,authenticated;
grant select on public.kb_sources to authenticated;
create policy kb_source_editor on public.kb_sources for select to authenticated using(public.kb_editor());
