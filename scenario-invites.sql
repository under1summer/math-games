-- Teacher-only scenario invitations. Source revisions are pinned. No access to games or runs.
begin;
create table if not exists public.mg_invites(
 code uuid primary key default gen_random_uuid(),
 mg uuid unique references public.mg_game_templates(id) on delete cascade,
 ng uuid unique references public.ng_game_templates(id) on delete cascade,
 revision timestamptz not null,
 check(num_nonnulls(mg,ng)=1)
);
create table if not exists public.mg_invite_copies(
 invitation uuid references public.mg_invites(code) on delete cascade,
 recipient uuid references auth.users(id) on delete cascade,
 mg uuid references public.mg_game_templates(id) on delete cascade,
 ng uuid references public.ng_game_templates(id) on delete cascade,
 primary key(invitation,recipient), check(num_nonnulls(mg,ng)=1)
);
alter table public.mg_invites enable row level security;
alter table public.mg_invite_copies enable row level security;
revoke all on public.mg_invites,public.mg_invite_copies from public,anon,authenticated;

create or replace function public.mg_invite(op text, ref uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid(); src uuid; ticket uuid; dest uuid; newer boolean;
 rev timestamptz; pinned timestamptz; owner uuid; label text; kind text;
 opts jsonb; rows_json jsonb; clean jsonb;
begin
 if u is null then raise exception 'Войдите в аккаунт'; end if;
 if op in ('enable','disable','status') then
  src:=ref;
  select updated_at into rev from public.ng_game_templates where id=src and owner_id=u for update;
  newer:=found;
  if not newer then
   select updated_at into rev from public.mg_game_templates where id=src and owner_id=u for update;
   if not found then raise exception 'Сценарий недоступен'; end if;
  end if;
  select code,revision into ticket,pinned from public.mg_invites
   where (newer and ng=src) or (not newer and mg=src);
  if op='disable' or pinned is distinct from rev then
   if op<>'status' then delete from public.mg_invites where code=ticket; end if;
   ticket:=null;
  end if;
  if op='enable' and ticket is null then
   insert into public.mg_invites(mg,ng,revision)
   values(case when not newer then src end,case when newer then src end,rev)
   returning code into ticket;
  end if;
  return jsonb_build_object('code',ticket);
 end if;
 if op is null or op not in ('preview','copy') then raise exception 'Неизвестное действие'; end if;
 select coalesce(ng,mg),ng is not null,revision into src,newer,pinned
 from public.mg_invites where code=ref;
 if newer then
  select owner_id,title,game_kind,settings,tasks,updated_at into owner,label,kind,opts,rows_json,rev
   from public.ng_game_templates where id=src for share;
 else
  select owner_id,title,game_kind,settings,tasks,updated_at into owner,label,kind,opts,rows_json,rev
   from public.mg_game_templates where id=src for share;
 end if;
 if owner is null or rev is distinct from pinned or not exists(select 1 from public.mg_invites where code=ref) then
  raise exception 'Ссылка отключена или сценарий изменился. Попросите новую ссылку.';
 end if;
 if op='preview' then
  return jsonb_build_object('title',label,'kind',kind,'count',jsonb_array_length(rows_json),'mine',owner=u);
 end if;
 if owner=u then return jsonb_build_object('id',src); end if;
 perform pg_advisory_xact_lock(hashtext(ref::text||u::text));
 select coalesce(ng,mg) into dest from public.mg_invite_copies where invitation=ref and recipient=u;
 if dest is not null then return jsonb_build_object('id',dest); end if;
 -- Only gameplay settings. Never import original team names, game titles or private bank references.
 select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into clean from jsonb_each(opts)
 where key in ('minutes','online','themes','tasks','rounds','interval','count','max_pip','width','height',
 'counts','field','color_order','batch_after','batch_size','single_bonus');
 clean:=clean||jsonb_build_object('title',label);
 if jsonb_typeof(opts->'names')='array' then
  clean:=clean||jsonb_build_object('names',(select jsonb_agg('Команда '||i order by i)
   from generate_series(1,jsonb_array_length(opts->'names')) i));
 end if;
 select coalesce(jsonb_agg(x-'bank_id'-'bank_version' order by ord),'[]'::jsonb) into rows_json
 from jsonb_array_elements(rows_json) with ordinality as e(x,ord);
 if newer then
  insert into public.ng_game_templates(owner_id,title,game_kind,settings,tasks)
   values(u,label,kind,clean,rows_json) returning id into dest;
 else
  insert into public.mg_game_templates(owner_id,title,game_kind,settings,tasks)
   values(u,label,kind,clean,rows_json) returning id into dest;
 end if;
 insert into public.mg_invite_copies(invitation,recipient,mg,ng)
 values(ref,u,case when not newer then dest end,case when newer then dest end);
 return jsonb_build_object('id',dest);
end $$;
revoke all on function public.mg_invite(text,uuid) from public,anon;
grant execute on function public.mg_invite(text,uuid) to authenticated;
notify pgrst,'reload schema';
commit;
select 'mg_invite_v1' as installed;
