create or replace function public.mg_room_roster(k text,g uuid,names jsonb,t text)returns void language plpgsql set search_path=''as $f$
#variable_conflict use_variable
declare n int:=jsonb_array_length(names);i int;team_table text;tid uuid;px int;py int;e jsonb;begin
if n not between 1 and 32 or exists(select 1 from jsonb_array_elements_text(names)v where length(trim(v))not between 1 and 60)or(select count(distinct value)from jsonb_array_elements_text(names))<>n then raise exception 'Укажите 1–32 разных названия';end if;
if(public.mg_room_engine(k,g)->>'started')::boolean then raise exception 'Состав игровых команд зафиксирован после старта';end if;
case k when 'od'then perform public.od_api('configure',g,t,jsonb_build_object('names',names));
when 'ab'then perform public.ab_api('configure',g,t,(select jsonb_build_object('names',names,'themes',x.themes,'tasks',x.tasks_per_theme,'minutes',x.minutes)from public.ab_games x where id=g));
when 'ps'then perform public.ps_api('configure',g,t,(select jsonb_build_object('names',names,'rounds',x.rounds,'interval',x.interval_min)from public.ps_games x where id=g));
when 'birzha'then select economy into e from public.bz_games where id=g;e:=e||jsonb_build_object('unique_max',least(coalesce((e->>'unique_max')::int,1),n-1),'rare_max',least(coalesce((e->>'rare_max')::int,n/2),n-1));
perform public.bz_configure(g,jsonb_build_object('names',names,'economy',e));
else
if k='iv'and n not between 2 and 12 then raise exception 'В Захватчиках нужно 2–12 команд';end if;
if k='iv'then update public.iv_cells c set owner_id=null,start_team=null,bid=0 where c.game_id=g and c.start_team in(select x.id from public.ng_teams x where x.game_id=g and x.position>n);end if;
delete from public.ng_teams x where x.game_id=g and x.position>n;
for i in 1..n loop
insert into public.ng_teams(game_id,position,name,token)values(g,i,names->>(i-1),gen_random_uuid()::text||gen_random_uuid()::text)on conflict(game_id,position)do update set name=excluded.name returning id into tid;
if k='iv'and not exists(select 1 from public.iv_cells c where c.game_id=g and c.start_team=tid)then
select c.x,c.y into px,py from public.iv_cells c where c.game_id=g and c.start_team is null order by coalesce((select min(abs(c.x-s.x)+abs(c.y-s.y))from public.iv_cells s where s.game_id=g and s.start_team is not null),999)desc,c.y,c.x limit 1;
if px is null then raise exception 'Не хватает стартовых клеток';end if;update public.iv_cells c set start_team=tid,owner_id=tid where c.game_id=g and c.x=px and c.y=py;end if;
end loop;
if k='iv'then perform public.iv_save_layout(g);end if;end case;end $f$;


do $f$declare sig text;src text;begin foreach sig in array array['public.mg_templates(text,jsonb)','public.ng_templates(text,jsonb)']loop
src:=pg_get_functiondef(sig::regprocedure);
src:=replace(src,'return(to_jsonb(tmpl)-''owner_id'')||','return(to_jsonb(tmpl)-''owner_id'')||jsonb_build_object(''settings'',public.mg_scenario_clean(tmpl.settings))||');
src:=replace(src,'v_settings:=tmpl.settings;','v_settings:=public.mg_scenario_clean(tmpl.settings);');
src:=replace(src,'tmpl.settings||jsonb_build_object','public.mg_scenario_clean(tmpl.settings)||jsonb_build_object');execute src;end loop;end $f$;

create or replace function public.mg_room_created()returns trigger language plpgsql security definer set search_path=''as $f$begin perform public.mg_room_register(case when TG_ARGV[0]='ng'then to_jsonb(new)->>'kind'else TG_ARGV[0]end,new.id);return new;end $f$;
create or replace function public.mg_room_roster(k text,g uuid,names jsonb,t text)returns void language plpgsql set search_path=''as $f$
#variable_conflict use_variable
declare n int:=jsonb_array_length(names);i int;team_table text;tid uuid;px int;py int;e jsonb;begin
if n not between 1 and 32 or exists(select 1 from jsonb_array_elements_text(names)v where length(trim(v))not between 1 and 60)or(select count(distinct value)from jsonb_array_elements_text(names))<>n then raise exception 'Укажите 1–32 разных названия';end if;
if(public.mg_room_engine(k,g)->>'started')::boolean then raise exception 'Состав игровых команд зафиксирован после старта';end if;
case k when 'od'then
if n not between 3 and 6 or exists(select 1 from jsonb_array_elements_text(names)v where length(trim(v))>50)then raise exception 'Нужно 3–6 разных названий до 50 символов';end if;
if exists(select 1 from public.od_packets where game_id=g)then raise exception 'Уже есть сдачи';end if;
e:=public.mg_room_engine(k,g)->'teams';
for i in 1..n loop
tid:=(e->(i-1)->>'id')::uuid;
if tid is null then insert into public.od_teams(game_id,name,token)values(g,trim(names->>(i-1)),gen_random_uuid()::text||gen_random_uuid()::text);
else update public.od_teams set name=trim(names->>(i-1))where id=tid and game_id=g;end if;
end loop;
delete from public.od_teams where game_id=g and id in(select(value->>'id')::uuid from jsonb_array_elements(e)with ordinality where ordinality>n);

when 'ab'then perform public.ab_api('configure',g,t,(select jsonb_build_object('names',names,'themes',x.themes,'tasks',x.tasks_per_theme,'minutes',x.minutes)from public.ab_games x where id=g));
when 'ps'then perform public.ps_api('configure',g,t,(select jsonb_build_object('names',names,'rounds',x.rounds,'interval',x.interval_min)from public.ps_games x where id=g));
when 'birzha'then select economy into e from public.bz_games where id=g;e:=e||jsonb_build_object('unique_max',least(coalesce((e->>'unique_max')::int,1),n-1),'rare_max',least(coalesce((e->>'rare_max')::int,n/2),n-1));
perform public.bz_configure(g,jsonb_build_object('names',names,'economy',e));
else
if k='iv'and n not between 2 and 12 then raise exception 'В Захватчиках нужно 2–12 команд';end if;
if k='iv'then update public.iv_cells c set owner_id=null,start_team=null,bid=0 where c.game_id=g and c.start_team in(select x.id from public.ng_teams x where x.game_id=g and x.position>n);end if;
delete from public.ng_teams x where x.game_id=g and x.position>n;
for i in 1..n loop
insert into public.ng_teams(game_id,position,name,token)values(g,i,names->>(i-1),gen_random_uuid()::text||gen_random_uuid()::text)on conflict(game_id,position)do update set name=excluded.name returning id into tid;
if k='iv'and not exists(select 1 from public.iv_cells c where c.game_id=g and c.start_team=tid)then
select c.x,c.y into px,py from public.iv_cells c where c.game_id=g and c.start_team is null order by coalesce((select min(abs(c.x-s.x)+abs(c.y-s.y))from public.iv_cells s where s.game_id=g and s.start_team is not null),999)desc,c.y,c.x limit 1;
if px is null then raise exception 'Не хватает стартовых клеток';end if;update public.iv_cells c set start_team=tid,owner_id=tid where c.game_id=g and c.x=px and c.y=py;end if;
end loop;
if k='iv'then perform public.iv_save_layout(g);end if;end case;end $f$;



do $f$declare sig text;src text;begin foreach sig in array array['public.mg_templates(text,jsonb)','public.ng_templates(text,jsonb)']loop
src:=pg_get_functiondef(sig::regprocedure);
src:=replace(src,'v_settings:=public.mg_scenario_clean(v_settings);','v_settings:=public.mg_scenario_clean(v_settings)||jsonb_build_object(''join_mode'',coalesce((select mode from public.mg_rooms where game_kind=k and game_id=gid),''ready''));');
src:=replace(src,'insert into public.mg_template_runs(owner_id','update public.mg_rooms set mode=case when tmpl.settings->>''join_mode''in(''individual'',''ready'',''auto'')then tmpl.settings->>''join_mode''else ''ready''end where game_kind=k and game_id=gid;insert into public.mg_template_runs(owner_id');
src:=replace(src,'insert into public.ng_template_runs values','update public.mg_rooms set mode=case when tmpl.settings->>''join_mode''in(''individual'',''ready'',''auto'')then tmpl.settings->>''join_mode''else ''ready''end where game_kind=k and game_id=gid;insert into public.ng_template_runs values');
execute src;end loop;end $f$;

create or replace function public.mg_room_api(op text,p jsonb default '{}')returns jsonb language plpgsql security definer set search_path=''as $f$
#variable_conflict use_variable
declare r public.mg_rooms;e jsonb;m public.mg_room_members;members jsonb;teams jsonb;rid uuid;ticket text:=coalesce(p->>'ticket','');tid uuid;v_name text;pin text;out_pins jsonb:='[]';host boolean:=false;started boolean;busy boolean;counter int:=0;n int;item jsonb;name_list jsonb;begin
if op='recent'then if auth.uid()is null then raise exception 'Войдите в кабинет';end if;
return coalesce((select jsonb_agg(jsonb_build_object('code',x.code,'kind',x.game_kind,'game',x.game_id,'host',x.host_token,'created_at',x.created_at))from(select *from public.mg_rooms where owner_id=auth.uid()and host_token is not null order by created_at desc limit 30)x),'[]');end if;
if p->>'game'is not null then select *into r from public.mg_rooms where game_id=(p->>'game')::uuid and game_kind=p->>'kind';else select *into r from public.mg_rooms where code=upper(trim(p->>'code'));end if;
if not found then
if p->>'game'is null then raise exception 'Комната не найдена. Проверьте шесть символов кода';end if;
if not public.mg_image_host(p->>'kind',(p->>'game')::uuid,p->>'host')then raise exception 'Нет доступа';end if;
rid:=public.mg_room_register(p->>'kind',(p->>'game')::uuid);select *into r from public.mg_rooms where id=rid;end if;rid:=r.id;
e:=public.mg_room_engine(r.game_kind,r.game_id);started:=(e->>'started')::boolean;
if op='lookup'then return jsonb_build_object('code',r.code,'kind',r.game_kind,'title',e->>'title','mode',r.mode,'started',started,'finished',e->'finished','teams',(select jsonb_agg(x-'token'-'game_id')from jsonb_array_elements(e->'teams')x));end if;
if op='resume'then return public.mg_room_state(rid,ticket);end if;
perform public.mg_room_lock(r.game_kind,r.game_id);select *into r from public.mg_rooms where id=rid for update;e:=public.mg_room_engine(r.game_kind,r.game_id);started:=(e->>'started')::boolean;

update public.mg_room_members mm set team_id=null,admitted=false where mm.room_id=rid and mm.team_id is not null and not exists(select 1 from jsonb_array_elements(e->'teams')x where x->>'id'=mm.team_id::text);
delete from public.mg_room_pins pp where pp.room_id=rid and not exists(select 1 from jsonb_array_elements(e->'teams')x where x->>'id'=pp.team_id::text);

if op='join'then
if ticket!~'^[0-9a-f]{64}$'then raise exception 'Некорректный ключ переподключения';end if;
select *into m from public.mg_room_members where room_id=rid and ticket_hash=sha256(convert_to(ticket,'UTF8'));
if found then return public.mg_room_state(rid,ticket);end if;
if(e->>'finished')::boolean then raise exception 'Эта игра уже завершена';end if;
if(select count(*)from public.mg_room_members where room_id=rid and not removed)>=512 then raise exception 'Комната заполнена';end if;
v_name:=trim(p->>'name');if v_name is null or length(v_name)not between 1 and 60 then raise exception 'Укажите имя до 60 символов';end if;
if exists(select 1 from public.mg_room_members where room_id=rid and lower(name)=lower(v_name)and not removed)then return jsonb_build_object('error','Имя уже используется. Восстановите своё подключение или уточните имя');end if;
busy:=started or r.released;
if r.mode='ready'then
if(select count(*)from public.mg_room_attempts where room_id=rid and created_at>now()-interval '10 minutes')>=30 then return jsonb_build_object('error','Слишком много неверных PIN. Попросите ведущего обновить PIN');end if;
tid:=(p->>'team')::uuid;
if not exists(select 1 from jsonb_array_elements(e->'teams')x where x->>'id'=tid::text)or not exists(select 1 from public.mg_room_pins x where room_id=rid and team_id=tid and x.pin_hash=extensions.crypt(coalesce(p->>'pin',''),x.pin_hash))then
insert into public.mg_room_attempts(room_id)values(rid);return jsonb_build_object('error','Команда или PIN указаны неверно');end if;
elsif r.mode='individual'and not busy then
select(x->>'id')::uuid into tid from jsonb_array_elements(e->'teams')x where not exists(select 1 from public.mg_room_members mm where mm.room_id=rid and mm.team_id=(x->>'id')::uuid and not mm.removed)limit 1;
if tid is not null then perform public.mg_room_rename(r.game_kind,r.game_id,tid,v_name);end if;
end if;
insert into public.mg_room_members(room_id,ticket_hash,name,team_id,admitted)values(rid,sha256(convert_to(ticket,'UTF8')),v_name,tid,not busy and r.mode<>'auto'and tid is not null);
return public.mg_room_state(rid,ticket);end if;
host:=public.mg_image_host(r.game_kind,r.game_id,coalesce(p->>'host',''))or(r.owner_id=auth.uid()and r.host_token is not null);
if not coalesce(host,false)then raise exception 'Нужна ссылка ведущего или вход в кабинет владельца';end if;
select *into r from public.mg_rooms where id=rid for update;
if auth.uid()is not null and(r.owner_id is null or r.owner_id=auth.uid())and nullif(p->>'host','')is not null then
update public.mg_rooms set owner_id=auth.uid(),host_token=p->>'host'where id=rid;end if;
if op='mode'then
if started or r.released or exists(select 1 from public.mg_room_members where room_id=rid and not removed)then raise exception 'Режим подключения выбирается до приёма участников';end if;
if coalesce(p->>'mode','')not in('individual','ready','auto')then raise exception 'Выберите режим подключения';end if;
update public.mg_rooms set mode=p->>'mode'where id=rid;
elsif op='roster'then
if started or r.released then raise exception 'Число команд меняется в ожидании до старта';end if;n:=(p->>'count')::int;if n is null or n not between 1 and 32 then raise exception 'Число команд: от 1 до 32';end if;
select jsonb_agg(coalesce(e->'teams'->(i-1)->>'name','Команда '||i))into name_list from generate_series(1,n)i;
perform public.mg_room_roster(r.game_kind,r.game_id,name_list,coalesce(nullif(p->>'host',''),r.host_token));
update public.mg_room_members set team_id=null,admitted=false where room_id=rid;
delete from public.mg_room_pins where room_id=rid;
elsif op='pins'then
for item in select *from jsonb_array_elements(e->'teams')loop
pin:=lpad((((('x'||substr(replace(gen_random_uuid()::text,'-',''),1,8))::bit(32)::bigint)%1000000))::text,6,'0');
insert into public.mg_room_pins values(rid,(item->>'id')::uuid,extensions.crypt(pin,extensions.gen_salt('bf',10)))on conflict(room_id,team_id)do update set pin_hash=excluded.pin_hash;
out_pins:=out_pins||jsonb_build_array(jsonb_build_object('team',item->>'id','name',item->>'name','pin',pin));end loop;
delete from public.mg_room_attempts where room_id=rid;
elsif op='distribute'then
if started or r.released or r.mode<>'auto'then raise exception 'Распределение выполняется в ожидании до старта';end if;
select jsonb_agg(x->>'id'order by random())into teams from jsonb_array_elements(e->'teams')x;n:=jsonb_array_length(teams);
if n=0 then raise exception 'Сначала создайте команды';end if;
for m in select *from public.mg_room_members where room_id=rid and not removed order by random()loop
update public.mg_room_members set team_id=(teams->>(counter%n))::uuid,admitted=true where id=m.id;counter:=counter+1;end loop;
elsif op='move'then
select *into m from public.mg_room_members where id=(p->>'member')::uuid and room_id=rid and not removed for update;
if not found then raise exception 'Участник не найден';end if;
if(started or r.released)and m.admitted then raise exception 'После допуска к игре команда участника зафиксирована';end if;
tid:=(p->>'team')::uuid;if not exists(select 1 from jsonb_array_elements(e->'teams')x where x->>'id'=tid::text)then raise exception 'Выберите существующую команду';end if;
if r.mode='individual'and exists(select 1 from public.mg_room_members where room_id=rid and team_id=tid and not removed and id<>m.id)then raise exception 'Это место игрока уже занято';end if;
update public.mg_room_members set team_id=tid,admitted=true where id=m.id;
if r.mode='individual'then perform public.mg_room_rename(r.game_kind,r.game_id,tid,m.name);end if;
elsif op='remove'then
if started or r.released then select *into m from public.mg_room_members where id=(p->>'member')::uuid and room_id=rid;if m.admitted then raise exception 'Участник уже допущен в игру. Его игровая ссылка сохраняется';end if;end if;
update public.mg_room_members set removed=true,admitted=false,team_id=null where room_id=rid and id=(p->>'member')::uuid;
elsif op='rename'then
if started then raise exception 'Названия меняются до старта';end if;perform public.mg_room_rename(r.game_kind,r.game_id,(p->>'team')::uuid,p->>'name');
elsif op='open'then
if exists(select 1 from public.mg_room_members where room_id=rid and not removed and(not admitted or team_id is null))then raise exception 'Распределите участников или оставьте опоздавших в ожидании';end if;
update public.mg_rooms set released=true where id=rid;
elsif op<>'host'then raise exception 'Неизвестное действие';end if;
select *into r from public.mg_rooms where id=rid;e:=public.mg_room_engine(r.game_kind,r.game_id);
select coalesce(jsonb_agg(jsonb_build_object('id',mm.id,'name',mm.name,'team',mm.team_id,'admitted',mm.admitted,'created_at',mm.created_at)order by mm.created_at),'[]')into members from public.mg_room_members mm where room_id=rid and not removed;
return jsonb_build_object('code',r.code,'kind',r.game_kind,'mode',r.mode,'released',r.released,'started',e->'started','finished',e->'finished','title',e->>'title','teams',(select coalesce(jsonb_agg(x-'token'-'game_id'||jsonb_build_object('pin_set',exists(select 1 from public.mg_room_pins pp where pp.room_id=rid and pp.team_id=(x->>'id')::uuid))),'[]')from jsonb_array_elements(e->'teams')x),'members',members,'pins',out_pins);end $f$;


create or replace function public.mg_room_api(op text,p jsonb default '{}')returns jsonb language plpgsql security definer set search_path=''as $f$
#variable_conflict use_variable
declare r public.mg_rooms;e jsonb;m public.mg_room_members;members jsonb;teams jsonb;rid uuid;ticket text:=coalesce(p->>'ticket','');tid uuid;v_name text;pin text;out_pins jsonb:='[]';host boolean:=false;started boolean;busy boolean;counter int:=0;n int;item jsonb;name_list jsonb;begin
if op='recent'then if auth.uid()is null then raise exception 'Войдите в кабинет';end if;
return coalesce((select jsonb_agg(jsonb_build_object('code',x.code,'kind',x.game_kind,'game',x.game_id,'host',x.host_token,'created_at',x.created_at))from(select *from public.mg_rooms where owner_id=auth.uid()and host_token is not null order by created_at desc limit 30)x),'[]');end if;
if p->>'game'is not null then select *into r from public.mg_rooms where game_id=(p->>'game')::uuid and game_kind=p->>'kind';else select *into r from public.mg_rooms where code=upper(trim(p->>'code'));end if;
if not found then
if p->>'game'is null then raise exception 'Комната не найдена. Проверьте шесть символов кода';end if;
if not public.mg_image_host(p->>'kind',(p->>'game')::uuid,p->>'host')then raise exception 'Нет доступа';end if;
rid:=public.mg_room_register(p->>'kind',(p->>'game')::uuid);select *into r from public.mg_rooms where id=rid;end if;rid:=r.id;
e:=public.mg_room_engine(r.game_kind,r.game_id);started:=(e->>'started')::boolean;
if op='lookup'then return jsonb_build_object('code',r.code,'kind',r.game_kind,'title',e->>'title','mode',r.mode,'started',started,'finished',e->'finished','teams',(select jsonb_agg(x-'token'-'game_id')from jsonb_array_elements(e->'teams')x));end if;
if op='resume'then return public.mg_room_state(rid,ticket);end if;
perform public.mg_room_lock(r.game_kind,r.game_id);select *into r from public.mg_rooms where id=rid for update;e:=public.mg_room_engine(r.game_kind,r.game_id);started:=(e->>'started')::boolean;

update public.mg_room_members mm set team_id=null,admitted=false where mm.room_id=rid and mm.team_id is not null and not exists(select 1 from jsonb_array_elements(e->'teams')x where x->>'id'=mm.team_id::text);
delete from public.mg_room_pins pp where pp.room_id=rid and not exists(select 1 from jsonb_array_elements(e->'teams')x where x->>'id'=pp.team_id::text);

if op='join'then
if ticket!~'^[0-9a-f]{64}$'then raise exception 'Некорректный ключ переподключения';end if;
select *into m from public.mg_room_members where room_id=rid and ticket_hash=sha256(convert_to(ticket,'UTF8'));
if found then return public.mg_room_state(rid,ticket);end if;
if(e->>'finished')::boolean then raise exception 'Эта игра уже завершена';end if;
if(select count(*)from public.mg_room_members where room_id=rid and not removed)>=512 then raise exception 'Комната заполнена';end if;
v_name:=trim(p->>'name');if v_name is null or length(v_name)not between 1 and 60 then raise exception 'Укажите имя до 60 символов';end if;
if exists(select 1 from public.mg_room_members where room_id=rid and lower(name)=lower(v_name)and not removed)then return jsonb_build_object('error','Имя уже используется. Восстановите своё подключение или уточните имя');end if;
busy:=started or r.released;
if r.mode='ready'then
if(select count(*)from public.mg_room_attempts where room_id=rid and created_at>now()-interval '10 minutes')>=30 then return jsonb_build_object('error','Слишком много неверных PIN. Попросите ведущего обновить PIN');end if;
tid:=(p->>'team')::uuid;
if not exists(select 1 from jsonb_array_elements(e->'teams')x where x->>'id'=tid::text)or not exists(select 1 from public.mg_room_pins x where room_id=rid and team_id=tid and x.pin_hash=extensions.crypt(coalesce(p->>'pin',''),x.pin_hash))then
insert into public.mg_room_attempts(room_id)values(rid);return jsonb_build_object('error','Команда или PIN указаны неверно');end if;
elsif r.mode='individual'and not busy then
select(x->>'id')::uuid into tid from jsonb_array_elements(e->'teams')x where not exists(select 1 from public.mg_room_members mm where mm.room_id=rid and mm.team_id=(x->>'id')::uuid and not mm.removed)limit 1;
if tid is null and nullif(r.host_token,'')is not null and jsonb_array_length(e->'teams')<(case r.game_kind when 'od'then 6 when 'ps'then 16 when 'iv'then 12 else 32 end)then
n:=jsonb_array_length(e->'teams');
select coalesce(jsonb_agg(x->>'name'),'[]')||jsonb_build_array('Место '||(n+1)||' · '||substr(gen_random_uuid()::text,1,6))into name_list from jsonb_array_elements(e->'teams')x;
begin
perform public.mg_room_roster(r.game_kind,r.game_id,name_list,r.host_token);e:=public.mg_room_engine(r.game_kind,r.game_id);
select(x->>'id')::uuid into tid from jsonb_array_elements(e->'teams')x where not exists(select 1 from public.mg_room_members mm where mm.room_id=rid and mm.team_id=(x->>'id')::uuid and not mm.removed)limit 1;
exception when others then tid:=null;end;
end if;
if tid is not null then perform public.mg_room_rename(r.game_kind,r.game_id,tid,v_name);end if;
end if;
insert into public.mg_room_members(room_id,ticket_hash,name,team_id,admitted)values(rid,sha256(convert_to(ticket,'UTF8')),v_name,tid,not busy and r.mode<>'auto'and tid is not null);
return public.mg_room_state(rid,ticket);end if;
host:=public.mg_image_host(r.game_kind,r.game_id,coalesce(p->>'host',''))or(r.owner_id=auth.uid()and r.host_token is not null);
if not coalesce(host,false)then raise exception 'Нужна ссылка ведущего или вход в кабинет владельца';end if;
select *into r from public.mg_rooms where id=rid for update;
if public.mg_image_host(r.game_kind,r.game_id,coalesce(p->>'host',''))then
update public.mg_rooms set owner_id=case when owner_id is null then auth.uid()else owner_id end,host_token=p->>'host'where id=rid;end if;
if op='mode'then
if started or r.released or exists(select 1 from public.mg_room_members where room_id=rid and not removed)then raise exception 'Режим подключения выбирается до приёма участников';end if;
if coalesce(p->>'mode','')not in('individual','ready','auto')then raise exception 'Выберите режим подключения';end if;
update public.mg_rooms set mode=p->>'mode'where id=rid;
elsif op='roster'then
if started or r.released then raise exception 'Число команд меняется в ожидании до старта';end if;n:=(p->>'count')::int;if n is null or n not between 1 and 32 then raise exception 'Число команд: от 1 до 32';end if;
select jsonb_agg(coalesce(e->'teams'->(i-1)->>'name','Команда '||i))into name_list from generate_series(1,n)i;
perform public.mg_room_roster(r.game_kind,r.game_id,name_list,coalesce(nullif(p->>'host',''),r.host_token));
update public.mg_room_members set team_id=null,admitted=false where room_id=rid;
delete from public.mg_room_pins where room_id=rid;
elsif op='pins'then
for item in select *from jsonb_array_elements(e->'teams')loop
pin:=lpad((((('x'||substr(replace(gen_random_uuid()::text,'-',''),1,8))::bit(32)::bigint)%1000000))::text,6,'0');
insert into public.mg_room_pins values(rid,(item->>'id')::uuid,extensions.crypt(pin,extensions.gen_salt('bf',10)))on conflict(room_id,team_id)do update set pin_hash=excluded.pin_hash;
out_pins:=out_pins||jsonb_build_array(jsonb_build_object('team',item->>'id','name',item->>'name','pin',pin));end loop;
delete from public.mg_room_attempts where room_id=rid;
elsif op='distribute'then
if started or r.released or r.mode<>'auto'then raise exception 'Распределение выполняется в ожидании до старта';end if;
select jsonb_agg(x->>'id'order by random())into teams from jsonb_array_elements(e->'teams')x;n:=jsonb_array_length(teams);
if n=0 then raise exception 'Сначала создайте команды';end if;
for m in select *from public.mg_room_members where room_id=rid and not removed order by random()loop
update public.mg_room_members set team_id=(teams->>(counter%n))::uuid,admitted=true where id=m.id;counter:=counter+1;end loop;
elsif op='move'then
select *into m from public.mg_room_members where id=(p->>'member')::uuid and room_id=rid and not removed for update;
if not found then raise exception 'Участник не найден';end if;
if(started or r.released)and m.admitted then raise exception 'После допуска к игре команда участника зафиксирована';end if;
tid:=(p->>'team')::uuid;if not exists(select 1 from jsonb_array_elements(e->'teams')x where x->>'id'=tid::text)then raise exception 'Выберите существующую команду';end if;
if r.mode='individual'and exists(select 1 from public.mg_room_members where room_id=rid and team_id=tid and not removed and id<>m.id)then raise exception 'Это место игрока уже занято';end if;
update public.mg_room_members set team_id=tid,admitted=true where id=m.id;
if r.mode='individual'then perform public.mg_room_rename(r.game_kind,r.game_id,tid,m.name);end if;
elsif op='remove'then
if started or r.released then select *into m from public.mg_room_members where id=(p->>'member')::uuid and room_id=rid;if m.admitted then raise exception 'Участник уже допущен в игру. Его игровая ссылка сохраняется';end if;end if;
update public.mg_room_members set removed=true,admitted=false,team_id=null where room_id=rid and id=(p->>'member')::uuid;
elsif op='rename'then
if started then raise exception 'Названия меняются до старта';end if;perform public.mg_room_rename(r.game_kind,r.game_id,(p->>'team')::uuid,p->>'name');
elsif op='open'then
if exists(select 1 from public.mg_room_members where room_id=rid and not removed and(not admitted or team_id is null))then raise exception 'Распределите участников или оставьте опоздавших в ожидании';end if;
update public.mg_rooms set released=true where id=rid;
elsif op<>'host'then raise exception 'Неизвестное действие';end if;
select *into r from public.mg_rooms where id=rid;e:=public.mg_room_engine(r.game_kind,r.game_id);
select coalesce(jsonb_agg(jsonb_build_object('id',mm.id,'name',mm.name,'team',mm.team_id,'admitted',mm.admitted,'created_at',mm.created_at)order by mm.created_at),'[]')into members from public.mg_room_members mm where room_id=rid and not removed;
return jsonb_build_object('code',r.code,'kind',r.game_kind,'mode',r.mode,'released',r.released,'started',e->'started','finished',e->'finished','title',e->>'title','teams',(select coalesce(jsonb_agg(x-'token'-'game_id'||jsonb_build_object('pin_set',exists(select 1 from public.mg_room_pins pp where pp.room_id=rid and pp.team_id=(x->>'id')::uuid))),'[]')from jsonb_array_elements(e->'teams')x),'members',members,'pins',out_pins);end $f$;



-- Keep old invitation URLs, but apply the same registered-teacher permissions.
create or replace function public.mg_invite(op text,ref uuid)returns jsonb language plpgsql security definer set search_path=''as $function$
declare u uuid:=auth.uid();src uuid;ticket uuid;dest uuid;meta public.mg_scenario_meta;t jsonb;pinned timestamptz;
begin
if u is null then raise exception 'Войдите в кабинет ведущего';end if;
if op in('enable','disable','status')then
select *into meta from public.mg_scenario_meta where id=ref and owner_id=u;
if not found then raise exception 'Сценарий недоступен';end if;
if op='enable'then raise exception 'Пригласите зарегистрированного ведущего через «Доступ и параметры»';end if;
select code into ticket from public.mg_invites where mg=ref or ng=ref;
if op='disable'then delete from public.mg_invites where code=ticket;ticket:=null;end if;
return jsonb_build_object('code',ticket);end if;
if op is null or op not in('preview','copy')then raise exception 'Неизвестное действие';end if;
select coalesce(ng,mg),revision into src,pinned from public.mg_invites where code=ref;
if src is null or not public.mg_scenario_access(src,case when op='preview'then 'get'else 'copy'end)then raise exception 'Доступ отозван или приглашение недоступно. Попросите автора пригласить вашу учётную запись';end if;
t:=public.mg_scenario_api('get',jsonb_build_object('id',src));
if(t->>'updated_at')::timestamptz is distinct from pinned then raise exception 'Сценарий изменился. Откройте его в библиотеке';end if;
if op='preview'then return jsonb_build_object('title',t->>'title','kind',t->>'game_kind','count',jsonb_array_length(t->'tasks'),'mine',public.mg_scenario_level(src)=4);end if;
if public.mg_scenario_level(src)=4 then return jsonb_build_object('id',src);end if;
perform pg_advisory_xact_lock(hashtext(ref::text||u::text));
select coalesce(ng,mg)into dest from public.mg_invite_copies where invitation=ref and recipient=u;
if dest is not null then return jsonb_build_object('id',dest);end if;
t:=public.mg_scenario_api('copy',jsonb_build_object('id',src));dest:=(t->>'id')::uuid;
insert into public.mg_invite_copies(invitation,recipient,mg,ng)values(ref,u,case when t->>'source'='mg'then dest end,case when t->>'source'='ng'then dest end);
return jsonb_build_object('id',dest);
end $function$;
