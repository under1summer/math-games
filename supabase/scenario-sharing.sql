
begin;
create table public.mg_teacher_profiles(user_id uuid primary key references auth.users(id)on delete cascade,display_name text not null default 'Ведущий'check(length(display_name)between 1 and 80));
create table public.mg_scenario_meta(id uuid primary key,source text not null check(source in('mg','ng')),owner_id uuid not null references auth.users(id)on delete cascade,visibility text not null default 'private'check(visibility in('private','invited','public')),grade_min int check(grade_min between 1 and 11),grade_max int check(grade_max between 1 and 11),topic text not null default ''check(length(topic)<=200),duration_minutes int check(duration_minutes between 1 and 1440),original_id uuid,original_author_id uuid references auth.users(id)on delete set null,original_author_name text,check(grade_max is null or grade_min is not null and grade_max>=grade_min));
create table public.mg_scenario_grants(scenario_id uuid references public.mg_scenario_meta(id)on delete cascade,user_id uuid references auth.users(id)on delete cascade,email text not null,permission text not null check(permission in('view','launch','edit')),primary key(scenario_id,user_id));
create index mg_scenario_library on public.mg_scenario_meta(visibility,grade_min,grade_max);
create index mg_scenario_grantee on public.mg_scenario_grants(user_id,scenario_id);
alter table public.mg_teacher_profiles enable row level security;alter table public.mg_scenario_meta enable row level security;alter table public.mg_scenario_grants enable row level security;
revoke all on public.mg_teacher_profiles,public.mg_scenario_meta,public.mg_scenario_grants from public,anon,authenticated;
insert into public.mg_scenario_meta(id,source,owner_id)select id,'mg',owner_id from public.mg_game_templates union all select id,'ng',owner_id from public.ng_game_templates;
create function public.mg_scenario_sync()returns trigger language plpgsql security definer set search_path=''as $f$begin
if TG_OP='DELETE'then delete from public.mg_scenario_meta where id=old.id;return old;end if;
insert into public.mg_scenario_meta(id,source,owner_id)values(new.id,TG_ARGV[0],new.owner_id)on conflict(id)do nothing;return new;end $f$;
create trigger mg_scenario_new after insert or delete on public.mg_game_templates for each row execute function public.mg_scenario_sync('mg');
create trigger ng_scenario_new after insert or delete on public.ng_game_templates for each row execute function public.mg_scenario_sync('ng');
create function public.mg_scenario_level(tid uuid)returns int language sql stable security definer set search_path=''as $f$
select case when auth.uid()is null then 0 when m.owner_id=auth.uid()then 4 else greatest(case when m.visibility='public'then 2 else 0 end,case when m.visibility<>'private'then coalesce((select case g.permission when 'view'then 1 when 'launch'then 2 when 'edit'then 3 end from public.mg_scenario_grants g where g.scenario_id=m.id and g.user_id=auth.uid()),0)else 0 end)end from public.mg_scenario_meta m where m.id=tid $f$;
create function public.mg_scenario_access(tid uuid,op text)returns boolean language sql stable security definer set search_path=''as $f$
select coalesce(public.mg_scenario_level(tid)>=case op when 'get'then 1 when 'view'then 1 when 'launch'then 2 when 'copy'then 2 when 'save'then 3 when 'rename'then 3 when 'edit'then 3 else 4 end,false) $f$;
create function public.mg_scenario_clean(s jsonb)returns jsonb language sql immutable set search_path=''as $f$
select(coalesce(s,'{}')-'names'-'teams'-'members'-'participants'-'results'-'hostToken'-'token'-'host'-'links')||case when jsonb_typeof(s->'names')='array'then jsonb_build_object('names',(select jsonb_agg('Команда '||i)from generate_series(1,jsonb_array_length(s->'names'))i))else '{}'::jsonb end $f$;
create function public.mg_scenario_image(fid uuid,permission text)returns boolean language sql stable security definer set search_path=''as $f$
select exists(select 1 from public.mg_game_templates t cross join lateral jsonb_array_elements(t.tasks)x where public.mg_scenario_access(t.id,permission)and fid=any(public.mg_image_ids(x->'content')))or exists(select 1 from public.ng_game_templates t cross join lateral jsonb_array_elements(t.tasks)x where public.mg_scenario_access(t.id,permission)and fid=any(public.mg_image_ids(x->'content'))) $f$;

-- Retain the existing scenario adapters and their snapshot/launch semantics.
do $f$declare sig text;src text;updated text;begin
foreach sig in array array['public.mg_templates(text,jsonb)','public.ng_templates(text,jsonb)']loop
src:=pg_get_functiondef(sig::regprocedure);
updated:=replace(src,'where id=tid and owner_id=u for update;','where id=tid and public.mg_scenario_access(tid,op)for update;');
if updated=src then raise exception 'Unexpected scenario access adapter: %',sig;end if;
-- Save participant-free defaults, never a roster or results from the run.
updated:=replace(updated,'if tid is null then insert into','v_settings:=public.mg_scenario_clean(v_settings);if tid is null then insert into');
-- Respect access revocation when loading originals, but a launched game is independent.
execute updated;end loop;
src:=pg_get_functiondef('public.mg_image_can_read(uuid,text,uuid,text)'::regprocedure);
updated:=replace(src,'if r.owner_id=auth.uid()or exists','if public.mg_scenario_image(fid,''view'')or r.owner_id=auth.uid()or exists');if updated=src then raise exception 'Unexpected condition-image reader';end if;execute updated;
src:=pg_get_functiondef('public.mg_images_authorize(jsonb,text,uuid)'::regprocedure);
updated:=replace(src,'if not coalesce(r.owner_id=auth.uid(),false)','if not public.mg_scenario_image(fid,''launch'')and not coalesce(r.owner_id=auth.uid(),false)');if updated=src then raise exception 'Unexpected image reuse authorization';end if;execute updated;
end $f$;

create function public.mg_scenario_api(op text,p jsonb default '{}')returns jsonb language plpgsql security definer set search_path=''as $f$
#variable_conflict use_variable
declare uid uuid:=auth.uid();m public.mg_scenario_meta;src jsonb;result jsonb;new_id uuid;target uuid;permission text;rows jsonb;v_settings jsonb;gmin int;gmax int;duration int;email text;level int;begin
if uid is null then raise exception 'Войдите в кабинет ведущего';end if;
insert into public.mg_teacher_profiles(user_id)values(uid)on conflict do nothing;
if op='profile'then
if p?'name'then update public.mg_teacher_profiles set display_name=trim(p->>'name')where user_id=uid;end if;
return jsonb_build_object('name',(select display_name from public.mg_teacher_profiles where user_id=uid));end if;
if op='search'then
with all_templates as(select id,title,game_kind,settings,tasks,updated_at from public.mg_game_templates union all select id,title,game_kind,settings,tasks,updated_at from public.ng_game_templates)
select coalesce(jsonb_agg(x order by x->>'updated_at'desc),'[]')into result from(
select to_jsonb(z) x from(
select t.id,t.title,t.game_kind,t.updated_at,jsonb_array_length(t.tasks)task_count,public.mg_task_status(t.tasks)task_status,public.mg_scenario_clean(t.settings)settings,mm.visibility,mm.grade_min,mm.grade_max,mm.topic,coalesce(mm.duration_minutes,(t.settings->>'minutes')::int,(t.settings->>'rounds')::int*(t.settings->>'interval')::int)duration_minutes,mm.owner_id author_id,coalesce(pr.display_name,'Ведущий')author,mm.original_author_id,mm.original_author_name,mm.original_id,public.mg_scenario_level(t.id)access_level
from all_templates t join public.mg_scenario_meta mm on mm.id=t.id left join public.mg_teacher_profiles pr on pr.user_id=mm.owner_id
where public.mg_scenario_access(t.id,'get')
and case coalesce(p->>'scope','public')when 'mine'then mm.owner_id=uid when 'shared'then mm.owner_id<>uid and exists(select 1 from public.mg_scenario_grants gg where gg.scenario_id=mm.id and gg.user_id=uid)else mm.visibility='public'end
and(nullif(p->>'kind','')is null or t.game_kind=p->>'kind')
and(nullif(p->>'query','')is null or position(lower(left(p->>'query',200))in lower(t.title||' '||mm.topic))>0)
and(nullif(p->>'topic','')is null or position(lower(left(p->>'topic',200))in lower(mm.topic))>0)
and(nullif(p->>'grade','')is null or(p->>'grade')::int between mm.grade_min and coalesce(mm.grade_max,mm.grade_min))
and(nullif(p->>'author','')is null or position(lower(left(p->>'author',80))in lower(coalesce(pr.display_name,'Ведущий')))>0)
and(nullif(p->>'max_minutes','')is null or coalesce(mm.duration_minutes,(t.settings->>'minutes')::int,(t.settings->>'rounds')::int*(t.settings->>'interval')::int)<=(p->>'max_minutes')::int)
order by t.updated_at desc limit 200)z)v;return result;end if;
select *into m from public.mg_scenario_meta where id=(p->>'id')::uuid for update;if not found then raise exception 'Сценарий недоступен';end if;level:=public.mg_scenario_level(m.id);
if level<1 then raise exception 'Доступ к сценарию закрыт';end if;
if m.source='mg'then select to_jsonb(t)into src from public.mg_game_templates t where id=m.id;else select to_jsonb(t)into src from public.ng_game_templates t where id=m.id;end if;
if op='get'then return(src-'owner_id')||jsonb_build_object('settings',case when level=4 then src->'settings'else public.mg_scenario_clean(src->'settings')end,'metadata',to_jsonb(m)-'owner_id','access_level',level,'author',coalesce((select display_name from public.mg_teacher_profiles where user_id=m.owner_id),'Ведущий'),'grants',case when level=4 then(select coalesce(jsonb_agg(jsonb_build_object('user',user_id,'email',g.email,'permission',g.permission)),'[]')from public.mg_scenario_grants g where scenario_id=m.id)else '[]'::jsonb end);end if;
if op='copy'then
if level<2 then raise exception 'Предоставлено только право просмотра';end if;
select jsonb_agg(jsonb_build_object('code',x->>'code','number',x->'number','theme',x->'theme','topic',x->'topic','round',x->'round','type',x->'type','meta',x->'meta','content',x->'content'))into rows from jsonb_array_elements(src->'tasks')x;
v_settings:=public.mg_scenario_clean(src->'settings');new_id:=gen_random_uuid();
if m.source='mg'then insert into public.mg_game_templates(id,owner_id,title,game_kind,settings,tasks)values(new_id,uid,left(coalesce(nullif(trim(p->>'title'),''),src->>'title'||' — копия'),100),src->>'game_kind',v_settings,coalesce(rows,'[]'));
else insert into public.ng_game_templates(id,owner_id,title,game_kind,settings,tasks)values(new_id,uid,left(coalesce(nullif(trim(p->>'title'),''),src->>'title'||' — копия'),100),src->>'game_kind',v_settings,coalesce(rows,'[]'));end if;
update public.mg_scenario_meta set grade_min=m.grade_min,grade_max=m.grade_max,topic=m.topic,duration_minutes=m.duration_minutes,original_id=coalesce(m.original_id,m.id),original_author_id=coalesce(m.original_author_id,m.owner_id),original_author_name=coalesce(m.original_author_name,(select display_name from public.mg_teacher_profiles where user_id=m.owner_id),'Ведущий')where id=new_id;
return jsonb_build_object('id',new_id,'source',m.source);end if;
if op='metadata'then
if level<3 then raise exception 'Нет права совместного редактирования';end if;
gmin:=nullif(p->>'grade_min','')::int;gmax:=nullif(p->>'grade_max','')::int;duration:=nullif(p->>'duration_minutes','')::int;
update public.mg_scenario_meta set grade_min=gmin,grade_max=gmax,topic=left(coalesce(p->>'topic',''),200),duration_minutes=duration where id=m.id;return '{}';end if;
if level<4 then raise exception 'Доступом управляет только автор сценария';end if;
if op='visibility'then
if coalesce(p->>'visibility','')not in('private','invited','public')then raise exception 'Выберите уровень видимости';end if;
update public.mg_scenario_meta set visibility=p->>'visibility'where id=m.id;
if p->>'visibility'='private'then delete from public.mg_scenario_grants where scenario_id=m.id;end if;
-- Old bearer invitations cannot bypass newly selected visibility.
delete from public.mg_invites where mg=m.id or ng=m.id;
return '{}';end if;
if op='invite'then
email:=lower(trim(p->>'email'));permission:=p->>'permission';
if permission not in('view','launch','edit')or permission is null then raise exception 'Выберите права приглашения';end if;
select id into target from auth.users where lower(auth.users.email)=email;
if target is null then raise exception 'Пригласить можно зарегистрированного ведущего. Проверьте полный адрес';end if;
if target=m.owner_id then raise exception 'Автор уже имеет полный доступ';end if;
insert into public.mg_scenario_grants values(m.id,target,email,permission)on conflict(scenario_id,user_id)do update set permission=excluded.permission,email=excluded.email;
update public.mg_scenario_meta set visibility=case when visibility='private'then 'invited'else visibility end where id=m.id;return '{}';end if;
if op='revoke'then delete from public.mg_scenario_grants where scenario_id=m.id and user_id=(p->>'user')::uuid;return '{}';end if;
raise exception 'Неизвестное действие';end $f$;
revoke all on function public.mg_scenario_sync(),public.mg_scenario_level(uuid),public.mg_scenario_access(uuid,text),public.mg_scenario_clean(jsonb),public.mg_scenario_image(uuid,text),public.mg_scenario_api(text,jsonb)from public,anon,authenticated;
grant execute on function public.mg_scenario_api(text,jsonb)to authenticated;
commit;
