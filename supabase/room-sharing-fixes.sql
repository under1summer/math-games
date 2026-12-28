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
