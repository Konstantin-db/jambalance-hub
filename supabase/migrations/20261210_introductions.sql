begin;
create table if not exists public.introductions (
 id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
 created_by uuid not null default auth.uid() references auth.users,
 details jsonb not null check (jsonb_typeof(details)='object' and coalesce(trim(details->>'name'),'')<>'' and coalesce(trim(details->>'source'),'')<>''),
 client_id uuid references public.clients(id)
);
alter table public.introductions enable row level security;
revoke all on public.introductions from public,anon,authenticated;
grant select,insert(details),update(details,client_id) on public.introductions to authenticated;
drop policy if exists staff on public.introductions;
create policy staff on public.introductions to authenticated using (exists(select 1 from public.profiles where id=auth.uid() and is_active is true)) with check (exists(select 1 from public.profiles where id=auth.uid() and is_active is true));
create or replace function public.convert_introduction(entry_id uuid, display_name text) returns uuid
language plpgsql security invoker set search_path='' as $convert$
declare r public.introductions; d jsonb; cid uuid;
begin
 select * into strict r from public.introductions where id=entry_id for update;
 if r.client_id is not null then return r.client_id; end if;
 if nullif(trim(display_name),'') is null then raise exception 'Укажите название клиента'; end if;
 d:=r.details;
 insert into public.clients(client_name,org_form,phone,email,tax_system,employees_count,status,notes,created_by,updated_by)
 values(trim(display_name),nullif(d->>'org',''),nullif(d->>'phone',''),nullif(d->>'email',''),nullif(d->>'tax',''),nullif(d->>'employees','')::integer,'active',
 concat_ws(chr(10),'Контакт: '||(d->>'name'),'Источник: '||(d->>'source'),'Деятельность: '||nullif(d->>'industry',''),'Кассы: '||nullif(d->>'cash',''),'Запрос: '||nullif(d->>'needs',''),'Мессенджер: '||nullif(d->>'messenger',''),'Стоимость: '||nullif(d->>'price','')),auth.uid(),auth.uid()) returning id into cid;
 if nullif(d->>'tax','') is not null then
 insert into public.client_tax_systems(client_id,tax_system,created_by,updated_by) values(cid,d->>'tax',auth.uid(),auth.uid());
 end if;
 update public.introductions set client_id=cid where id=entry_id;
 return cid;
end;
$convert$;
revoke all on function public.convert_introduction(uuid,text) from public,anon;
grant execute on function public.convert_introduction(uuid,text) to authenticated;
commit;
