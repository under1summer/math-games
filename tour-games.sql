-- Additive rules for Five by Five, Primordial Soup and Spectrum.
begin;
create table if not exists public.tg_plays(id uuid primary key references public.ng_submissions(id)on delete cascade,game_id uuid not null references public.ng_games(id)on delete cascade,team_id uuid not null references public.ng_teams(id)on delete cascade,cell int not null check(cell between 1 and 100),color int not null check(color between 1 and 4));
create index if not exists tg_plays_team on public.tg_plays(game_id,team_id);
create table if not exists public.tg_moves(anchor uuid primary key references public.ng_submissions(id)on delete cascade,game_id uuid not null references public.ng_games(id)on delete cascade,team_id uuid not null references public.ng_teams(id)on delete cascade,code text not null);
alter table public.tg_plays enable row level security;alter table public.tg_moves enable row level security;
revoke all on public.tg_plays,public.tg_moves from public,anon,authenticated;
create or replace function public.tg_settings(k text,p jsonb)returns jsonb language plpgsql set search_path=''as $$
declare a int:=coalesce((p->>'batch_after')::int,1);bonus boolean:=coalesce((p->>'single_bonus')::boolean,true);begin
if a not in(1,2)then raise exception 'Выдача: по 2 задачи за одну сдачу или по 4 за две';end if;
return case k when 'five'then jsonb_build_object('batch_after',a,'batch_size',a*2,'single_bonus',bonus)when 'spectrum'then jsonb_build_object('color_order','[1,2,3,4,5,6,7,1,2,3,4,5,6,7,1,2,3,4,5,6,7]'::jsonb)else jsonb_build_object('width',10,'height',10,'field','[3,0,0,0,0,2,0,0,2,4,0,0,0,3,0,2,3,2,0,0,0,3,3,0,0,3,0,0,0,3,0,0,0,0,0,2,2,2,3,0,0,2,0,2,2,0,0,1,0,3,0,1,1,0,1,0,0,0,1,0,0,0,0,0,0,0,0,1,4,0,2,2,2,3,1,0,3,1,3,0,1,0,4,3,3,0,1,0,3,0,1,0,0,2,2,0,0,3,1,3]'::jsonb)end;
end $$;
create or replace function public.tg_setup(g uuid)returns void language plpgsql set search_path=''as $$
declare gg public.ng_games;i int;n int;c int;m jsonb;begin select *into strict gg from public.ng_games where id=g;n:=case gg.kind when 'five'then 25 when 'soup'then 24 else 21 end;
for i in 1..n loop c:=(i-1)%7+1;m:=case gg.kind when 'five'then jsonb_build_object('row',(i-1)/5+1,'col',(i-1)%5+1)when 'spectrum'then jsonb_build_object('position',i,'color',c,'price',case when c<=3 then 1 when c<=5 then 2 else 4 end)else '{}'::jsonb end;
insert into public.ng_slots values(g,i::text,i,m);insert into public.mg_task_copies(game_kind,game_id,code,content)values(gg.kind,g,i::text,public.mg_validate('{"condition":"","mode":"manual","key":"","kind":"standard"}'));end loop;end $$;
create or replace function public.tg_five_score(correct text[],single_bonus boolean)returns int language plpgsql immutable set search_path=''as $$
declare total int:=case when single_bonus then cardinality(correct)else 0 end;x int;y int;len int;d int;dx int;dy int;begin
for y in 0..4 loop for x in 0..4 loop for d in 1..4 loop dx:=case when d=2 then 0 when d=4 then -1 else 1 end;dy:=case when d=1 then 0 else 1 end;
for len in 3..5 loop if x+dx*(len-1)between 0 and 4 and y+dy*(len-1)between 0 and 4 and not exists(select 1 from generate_series(0,len-1)i where not((1+(y+dy*i)*5+x+dx*i)::text=any(correct)))then total:=total+len;end if;end loop;end loop;end loop;end loop;return total;end $$;
create or replace function public.tg_soup_score(field jsonb)returns jsonb language plpgsql immutable set search_path=''as $$
declare areas jsonb:='[]';product int:=1;color int;i int;z int;q int[];seen boolean[];size int;largest int;nb int;begin
if jsonb_array_length(field)<>100 then raise exception 'Поле должно содержать 100 клеток';end if;
for color in 1..4 loop seen:=array_fill(false,array[100]);largest:=0;
for i in 1..100 loop if not seen[i]and(field->>(i-1))::int=color then q:=array[i];seen[i]:=true;size:=0;
while cardinality(q)>0 loop z:=q[1];q:=q[2:];size:=size+1;
for nb in select n from unnest(array[z-10,z+10,case when(z-1)%10>0 then z-1 else 0 end,case when z%10>0 then z+1 else 0 end])n where n between 1 and 100 loop if not seen[nb]and(field->>(nb-1))::int=color then seen[nb]:=true;q:=array_append(q,nb);end if;end loop;end loop;largest:=greatest(largest,size);end if;end loop;
areas:=areas||jsonb_build_array(largest);product:=product*largest;end loop;return jsonb_build_object('total',product,'areas',areas);end $$;
create or replace function public.tg_targets(remaining int[],current_code int,step int)returns int[] language plpgsql immutable set search_path=''as $$
declare result int[]:='{}';d int;i int;pos int;cnt int;closest int;dist int:=22;v int;dd int;begin
if cardinality(remaining)=0 then return result;elsif cardinality(remaining)=1 then return remaining;end if;
foreach d in array array[1,-1]loop cnt:=0;for i in 1..21 loop pos:=((current_code-1+d*i)%21+21)%21+1;if pos=any(remaining)then cnt:=cnt+1;if cnt=step then if not(pos=any(result))then result:=array_append(result,pos);end if;exit;end if;end if;end loop;end loop;
-- Same final-cell fallback as the author's interactive example.
if cardinality(result)=0 then foreach v in array remaining loop dd:=least((v-current_code+21)%21,(current_code-v+21)%21);if dd<dist then dist:=dd;closest:=v;end if;end loop;result:=array[closest];end if;return result;end $$;
create or replace function public.tg_board(g uuid,team uuid)returns jsonb language plpgsql stable set search_path=''as $$
#variable_conflict use_column
declare gg public.ng_games;s public.ng_slots;q public.ng_submissions;p record;used text[];correct text[];remaining int[];n int;sent int;solved int;pending int;issued int;credits int:=0;total int:=0;step int:=2;current_code text;targets int[]:='{}';cells jsonb:='[]';field jsonb;areas jsonb:='[]';st text;available boolean;cnt int;c int;bonus int[]:=array[10,12,15,18,21,25,30];last_id uuid;last_code int;last_status text;begin
select *into strict gg from public.ng_games where id=g;
select coalesce(array_agg(code order by seq),'{}'),coalesce(array_agg(code order by seq)filter(where status='yes'),'{}'),count(*),count(*)filter(where status='yes'),count(*)filter(where status='pending')into used,correct,sent,solved,pending from public.ng_submissions where game_id=g and team_id=team and status<>'cancelled';
select count(*)into n from public.ng_slots where game_id=g;
if gg.kind='five'then select count(*)into issued from public.ng_issued where game_id=g and team_id=team;credits:=greatest(0,least(25,2+(sent/(gg.settings->>'batch_after')::int)*(gg.settings->>'batch_size')::int)-issued);total:=public.tg_five_score(correct,(gg.settings->>'single_bonus')::boolean);
elsif gg.kind='soup'then field:=gg.settings->'field';for p in select t.*,a.status from public.tg_plays t join public.ng_submissions a on a.id=t.id where t.game_id=g and t.team_id=team and a.status<>'cancelled'loop field:=jsonb_set(field,array[(p.cell-1)::text],to_jsonb(case p.status when 'yes'then p.color when 'no'then -1 else -2 end));end loop;areas:=public.tg_soup_score(field);total:=(areas->>'total')::int;areas:=areas->'areas';
else
current_code:='1';for q in select *from public.ng_submissions where game_id=g and team_id=team and status<>'cancelled'order by seq loop last_id:=q.id;last_code:=q.code::int;last_status:=q.status;if q.status='yes'then step:=least(3,step+1);elsif q.status='no'then step:=greatest(1,step-1);end if;end loop;
if last_id is not null then current_code:=null;if last_status<>'pending'then select code into current_code from public.tg_moves where anchor=last_id;if current_code is null then select coalesce(array_agg(position order by position),'{}')into remaining from public.ng_slots where game_id=g and not(code=any(used));targets:=public.tg_targets(remaining,last_code,step);end if;end if;end if;
for c in 1..7 loop select count(*)into cnt from public.ng_slots where game_id=g and(meta->>'color')::int=c and code=any(correct);total:=total+cnt*case when c<=3 then 1 when c<=5 then 2 else 4 end+case when cnt=3 then bonus[c]else 0 end;end loop;end if;
for s in select *from public.ng_slots where game_id=g order by position loop select status into st from public.ng_submissions where game_id=g and team_id=team and code=s.code and status<>'cancelled'order by seq desc limit 1;st:=coalesce(st,'empty');available:=st='empty'and case when gg.kind='five'then exists(select 1 from public.ng_issued where game_id=g and team_id=team and code=s.code)when gg.kind='spectrum'then s.code=current_code and pending=0 else true end;
cells:=cells||jsonb_build_array(jsonb_build_object('code',s.code,'status',st,'done',st<>'empty','attempts',case when st='empty'then 0 else 1 end,'available',coalesce(available,false),'selectable',st='empty'and case when gg.kind='five'then credits>0 and not exists(select 1 from public.ng_issued where game_id=g and team_id=team and code=s.code)when gg.kind='spectrum'then s.position=any(targets)else false end,'meta',s.meta,'score',case when st='yes'and gg.kind='spectrum'then(s.meta->>'price')::int else 0 end));end loop;
return jsonb_build_object('total',total,'score',total,'sent',sent,'solved',solved,'pending',pending,'cells',cells,'finished',sent=n and pending=0,'credits',credits,'step',step,'current',current_code,'targets',to_jsonb(targets),'field',field,'areas',areas);end $$;
create or replace function public.tg_choose(g uuid,t text,p jsonb)returns jsonb language plpgsql security definer set search_path=''as $$
declare gg public.ng_games;tm public.ng_teams;host boolean;b jsonb;cell jsonb;anchor_id uuid;begin
select *into strict gg from public.ng_games where id=g for update;host:=public.ng_host(gg.kind,g,t);
if host then if gg.online then raise exception 'Выбирает команда по своей ссылке';end if;select *into tm from public.ng_teams where game_id=g and id=(p->>'team')::uuid;else select *into tm from public.ng_teams where game_id=g and token=t;if not gg.online then raise exception 'Выбирает ведущий в аудитории';end if;end if;
if tm.id is null then raise exception 'Нет доступа к команде';end if;if gg.started_at is null or gg.closed or gg.ends_at<=clock_timestamp()then raise exception 'Игра не идёт';end if;
if gg.kind='five'and exists(select 1 from public.ng_issued where game_id=g and team_id=tm.id and code=p->>'code')then return public.ng_state(g,t);end if;
select id into anchor_id from public.ng_submissions where game_id=g and team_id=tm.id and status<>'cancelled'order by seq desc limit 1;
if gg.kind='spectrum'and exists(select 1 from public.tg_moves where anchor=anchor_id and code=p->>'code')then return public.ng_state(g,t);end if;
b:=public.tg_board(g,tm.id);select x into cell from jsonb_array_elements(b->'cells')x where x->>'code'=p->>'code';if not coalesce((cell->>'selectable')::boolean,false)then raise exception 'Эту задачу сейчас выбрать нельзя';end if;
if gg.kind='five'then insert into public.ng_issued values(g,tm.id,p->>'code');elsif gg.kind='spectrum'then insert into public.tg_moves values(anchor_id,g,tm.id,p->>'code');else raise exception 'В этой игре нет выбора следующей задачи';end if;
insert into public.ng_events(game_id,action,data)values(g,'choose',jsonb_build_object('team',tm.id,'code',p->>'code'));update public.ng_lifecycle set activity_at=now()where game_id=g;return public.ng_state(g,t);end $$;
create or replace function public.tg_validate(g uuid,team uuid,p jsonb)returns void language plpgsql set search_path=''as $$
declare b jsonb;cell int;color int;begin
if exists(select 1 from public.ng_games where id=g and kind='soup')then cell:=(p->>'cell')::int;color:=(p->>'color')::int;if cell is null or color is null or cell not between 1 and 100 or color not between 1 and 4 then raise exception 'До отправки выберите пустую клетку и цвет';end if;b:=public.tg_board(g,team);if(b->'field'->>(cell-1))::int<>0 then raise exception 'Клетка уже занята или зарезервирована отправленным решением';end if;end if;end $$;
create or replace function public.tg_record(g uuid,team uuid,id uuid,p jsonb)returns void language plpgsql set search_path=''as $$begin
if exists(select 1 from public.ng_games where ng_games.id=g and kind='soup')then insert into public.tg_plays values(id,g,team,(p->>'cell')::int,(p->>'color')::int);end if;end $$;
create or replace function public.tg_guard()returns trigger language plpgsql set search_path=''as $$begin
if old.status is distinct from new.status and exists(select 1 from public.ng_games where id=old.game_id and kind='spectrum')then
if exists(select 1 from public.ng_submissions where game_id=old.game_id and team_id=old.team_id and seq>old.seq and status<>'cancelled')then raise exception 'От этой оценки зависит маршрут. Сначала верните последующие сдачи, начиная с последней';end if;
delete from public.tg_moves where anchor=old.id;end if;return new;end $$;
drop trigger if exists tg_route_guard on public.ng_submissions;
create trigger tg_route_guard before update of status on public.ng_submissions for each row execute function public.tg_guard();
revoke all on function public.tg_settings(text,jsonb),public.tg_setup(uuid),public.tg_five_score(text[],boolean),public.tg_soup_score(jsonb),public.tg_targets(int[],int,int),public.tg_board(uuid,uuid),public.tg_choose(uuid,text,jsonb),public.tg_validate(uuid,uuid,jsonb),public.tg_record(uuid,uuid,uuid,jsonb),public.tg_guard()from public,anon,authenticated;
-- Append dispatch only for the new kinds. Existing branches and capability checks stay intact.
do $$declare tb text;cn text;col text;expr text;begin
for tb,cn,col in select *from(values('ng_games','ng_games_kind_check','kind'),('ng_game_templates','ng_game_templates_game_kind_check','game_kind'))x loop
select pg_get_expr(c.conbin,c.conrelid)into expr from pg_constraint c where c.conrelid=('public.'||tb)::regclass and c.conname=cn;
if position('spectrum' in expr)=0 then execute format('alter table public.%I drop constraint %I',tb,cn);execute format('alter table public.%I add constraint %I check ((%s) or %I in (''five'',''soup'',''spectrum''))',tb,cn,expr,col);end if;end loop;end $$;
create or replace function pg_temp.tg_patch(sig text,a text,b text)returns void language plpgsql as $$declare src text;begin src:=pg_get_functiondef(sig::regprocedure);if position(b in src)>0 then return;end if;if position(a in src)=0 then raise exception 'Unexpected integration point in %',sig;end if;execute replace(src,a,b);end $$;
select pg_temp.tg_patch('public.ng_setup(uuid)',$a$select *into strict gg from public.ng_games where id=g;$a$,$b$select *into strict gg from public.ng_games where id=g;if gg.kind in('five','soup','spectrum')then perform public.tg_setup(g);return;end if;$b$);
select pg_temp.tg_patch('public.ng_board(uuid,uuid)',$a$select *into strict gg from public.ng_games where id=g;$a$,$b$select *into strict gg from public.ng_games where id=g;if gg.kind in('five','soup','spectrum')then return public.tg_board(g,team);end if;$b$);
select pg_temp.tg_patch('public.ng_api(text,uuid,text,jsonb)',$a$k not in('p52','xo','maze','bonus','domino')$a$,$b$k not in('p52','xo','maze','bonus','domino','five','soup','spectrum')$b$);
select pg_temp.tg_patch('public.ng_api(text,uuid,text,jsonb)',$a$names:=coalesce(payload->'names'$a$,$b$if k in('five','soup','spectrum')then settings:=settings||public.tg_settings(k,payload);if nullif(trim(payload->>'title'),'')is null then payload:=payload||jsonb_build_object('title',case k when 'five'then 'Пять на пять'when 'soup'then 'Первичный бульон'else 'Спектр'end);end if;end if;names:=coalesce(payload->'names'$b$);
select pg_temp.tg_patch('public.ng_api(text,uuid,text,jsonb)',$a$if op='state'then return public.ng_state(game,token);end if;$a$,$b$if op='state'then return public.ng_state(game,token);end if;if op='choose'and gg.kind in('five','soup','spectrum')then return public.tg_choose(game,token,payload);end if;$b$);
select pg_temp.tg_patch('public.ng_api(text,uuid,text,jsonb)',$a$gg.kind in('p52','xo','iv')$a$,$b$gg.kind in('p52','xo','iv','soup','spectrum')$b$);
select pg_temp.tg_patch('public.ng_api(text,uuid,text,jsonb)',$a$answer:=coalesce(payload->>'answer','');$a$,$b$if gg.kind in('five','soup','spectrum')then perform public.tg_validate(game,tm.id,payload);end if;answer:=coalesce(payload->>'answer','');$b$);
select pg_temp.tg_patch('public.ng_api(text,uuid,text,jsonb)',$a$perform public.ng_issue(game,tm.id,slot.code,st);$a$,$b$if gg.kind in('five','soup','spectrum')then perform public.tg_record(game,tm.id,pid,payload);else perform public.ng_issue(game,tm.id,slot.code,st);end if;$b$);
commit;
