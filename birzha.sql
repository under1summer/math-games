-- Existing birzha workbenches remain the session/task/scenario identity.
begin;
create table if not exists public.bz_games(id uuid primary key references public.mg_workbenches(id)on delete cascade,minutes int not null default 75,online boolean not null default true,economy jsonb not null default '{}',started_at timestamptz,ends_at timestamptz,ended_at timestamptz,pause_at timestamptz,pauses jsonb not null default '[]');
create table if not exists public.bz_teams(id uuid primary key default gen_random_uuid(),game_id uuid not null references public.bz_games(id)on delete cascade,position int not null,name text not null,token text not null,unique(game_id,position));
create table if not exists public.bz_answers(seq bigint generated always as identity unique,id uuid primary key,game_id uuid not null references public.bz_games(id)on delete cascade,team_id uuid not null references public.bz_teams(id)on delete cascade,code text not null,received_at timestamptz not null,answer text not null default '',solution jsonb,files jsonb not null default '[]',status text not null check(status in('yes','no','pending','cancelled')),note text not null default '');
create index if not exists bz_answer_order on public.bz_answers(game_id,code,received_at,seq);
create index if not exists bz_answer_team on public.bz_answers(game_id,team_id,code);
create table if not exists public.bz_investments(id uuid primary key,game_id uuid not null references public.bz_games(id)on delete cascade,team_id uuid not null references public.bz_teams(id)on delete cascade,code text not null,created_at timestamptz not null,unique(game_id,team_id,code));
create table if not exists public.bz_events(id bigint generated always as identity primary key,game_id uuid not null references public.bz_games(id)on delete cascade,created_at timestamptz not null default clock_timestamp(),action text not null,data jsonb not null default '{}');
alter table public.bz_games enable row level security;alter table public.bz_teams enable row level security;alter table public.bz_answers enable row level security;alter table public.bz_investments enable row level security;alter table public.bz_events enable row level security;
revoke all on public.bz_games,public.bz_teams,public.bz_answers,public.bz_investments,public.bz_events from public,anon,authenticated;

create or replace function public.bz_recommend(n int,q int,m int,s numeric default null,profile text default 'balanced',p0 int default 20)returns jsonb language plpgsql immutable set search_path=''as $$declare ratio numeric;expected numeric:=coalesce(s,least(q,greatest(1,round(m/6.0))));begin
if n is null or q is null or m is null or p0 is null or n not between 1 and 64 or q not between 1 and 1000 or m not between 1 and 1440 or expected not between 1 and q or p0 not between 1 and 10000 then raise exception 'Команд: 1–64; задач: 1–1000; минут: 1–1440; ожидаемых решений: 1…число задач';end if;
ratio:=case profile when 'balanced'then .7 when 'dynamic'then .5 when 'strategic'then .8 when 'custom'then .7 else null end;if ratio is null then raise exception 'Выберите профиль экономики';end if;
return jsonb_build_object('profile',profile,'p0',p0,'pmin',greatest(1,round(p0*ratio)),'gamma',1,'model','formula','expected',expected,'investments',false,'markers',least(q,greatest(1,round(.2*expected))),'multiplier',1.5,'rarity',false,'unique_max',case when n=1 then 0 else 1 end,'rare_max',floor(n/2.0),'unique_percent',30,'rare_percent',10,'penalties',false,'penalty',1,'insight',false,'insight_lead',least(15,m*.25),'insight_popularity',greatest(0,floor(n*least(.5,expected/q/2))),'insight_price',round(p0*(1+ratio)/2));end $$;
create or replace function public.bz_economy(e jsonb,n int,q int,m int)returns jsonb language plpgsql immutable set search_path=''as $$declare r jsonb;prices jsonb:='[]';a int;b int;i int;v int;prev int;gamma numeric;begin
r:=public.bz_recommend(n,q,m,coalesce((e->>'expected')::numeric,least(q,greatest(1,round(m/6.0)))),coalesce(e->>'profile','balanced'),coalesce((e->>'p0')::int,20))||coalesce(e,'{}');a:=(r->>'p0')::int;b:=(r->>'pmin')::int;gamma:=(r->>'gamma')::numeric;
if a not between 1 and 10000 or b not between 1 and a or gamma not between .05 and 10 or(r->>'markers')::int not between 0 and q or(r->>'multiplier')::numeric not between 1 and 10 or(r->>'unique_max')::int not between 0 and greatest(0,n-1)or(r->>'rare_max')::int not between (r->>'unique_max')::int and greatest(0,n-1)or(r->>'unique_percent')::numeric not between 0 and 300 or(r->>'rare_percent')::numeric not between 0 and 300 or(r->>'penalty')::int not between 0 and 10000 or(r->>'insight_lead')::numeric not between 0 and m or(r->>'insight_popularity')::int not between 0 and n or(r->>'insight_price')::int not between 0 and 10000 then raise exception 'Проверьте границы параметров экономики';end if;
if r->>'model'not in('formula','manual')then raise exception 'Выберите модель цены';end if;
if n=1 then prices:=jsonb_build_array(a);r:=r||'{"rarity":false,"insight":false}';elsif r->>'model'='manual'then
prices:=r->'prices';if jsonb_typeof(prices)is distinct from 'array'or jsonb_array_length(prices)<>n then raise exception 'В ручной шкале нужна ровно одна цена для каждой команды';end if;prev:=a;for i in 0..n-1 loop v:=(prices->>i)::int;if v not between b and prev or(i=0 and v<>a)or(i=n-1 and v<>b)then raise exception 'Цены должны убывать от стартовой до минимальной';end if;prev:=v;end loop;
else for i in 0..n-1 loop prices:=prices||to_jsonb(round(a-(a-b)*power(i::numeric/(n-1),gamma))::int);end loop;end if;
return r||jsonb_build_object('prices',prices);end $$;
create or replace function public.bz_warnings(e jsonb,n int,q int)returns jsonb language plpgsql immutable set search_path=''as $$declare w jsonb:='[]';share numeric;begin
if(e->>'pmin')::numeric/(e->>'p0')::numeric<.5 then w:=w||'"Цена падает более чем вдвое: ранние решения получают сильное преимущество."'::jsonb;end if;
if coalesce((e->>'rarity')::boolean,false)and greatest((e->>'unique_percent')::numeric,(e->>'rare_percent')::numeric)>50 then w:=w||'"Бонусы редкости превышают половину стартовой цены."'::jsonb;end if;
share:=least((e->>'markers')::numeric,(e->>'expected')::numeric)*((e->>'multiplier')::numeric-1)/greatest(1,(e->>'expected')::numeric);
if coalesce((e->>'investments')::boolean,false)and(share>.35 or(e->>'multiplier')::numeric>2)then w:=w||'"Инвестиции могут составить непропорционально большую часть результата."'::jsonb;end if;
if coalesce((e->>'penalties')::boolean,false)and(e->>'penalty')::int>(e->>'pmin')::int/2 then w:=w||'"Штраф за попытку велик по сравнению с ценой решения."'::jsonb;end if;
if n=1 then w:=w||'"Одна команда: цена постоянна, бонусы редкости и инсайд отключены."'::jsonb;end if;return w;end $$;
create or replace function public.bz_finished(g uuid)returns timestamptz language sql stable set search_path=''as $$select coalesce(ended_at,case when pause_at is null and ends_at<=clock_timestamp()then ends_at end)from public.bz_games where id=g$$;
create or replace function public.bz_accepts(g uuid,ts timestamptz)returns boolean language sql stable set search_path=''as $$select coalesce(started_at<=ts and ts<least(ends_at,coalesce(ended_at,ends_at))and not exists(select 1 from jsonb_array_elements(pauses)p where(p->>'start')::timestamptz<=ts and(p->>'end'is null or ts<(p->>'end')::timestamptz)),false)from public.bz_games where id=g$$;

-- Configuration extends an existing preparation session; no task content is discarded.
create or replace function public.bz_configure(g uuid,p jsonb default '{}')returns void language plpgsql set search_path=''as $$
#variable_conflict use_column
declare gg public.bz_games;names jsonb;count_tasks int;wanted int;v_minutes int;n int;i int;v_code text;e jsonb;begin
perform 1 from public.mg_workbenches where id=g for update;if not found then raise exception 'Набор задач не найден';end if;
insert into public.bz_games(id)values(g)on conflict do nothing;select *into gg from public.bz_games where id=g;if gg.started_at is not null then raise exception 'Настройки зафиксированы после старта';end if;
select count(*)into count_tasks from public.mg_task_copies where game_kind='birzha'and game_id=g;wanted:=coalesce((p->>'count')::int,nullif(count_tasks,0),12);v_minutes:=coalesce((p->>'minutes')::int,gg.minutes);
if wanted not between 1 and 1000 or v_minutes not between 1 and 1440 then raise exception 'Задач: 1–1000, минут: 1–1440';end if;
names:=coalesce(p->'names',(select jsonb_agg(name order by position)from public.bz_teams where game_id=g),'["Команда 1","Команда 2","Команда 3","Команда 4","Команда 5","Команда 6"]');
if jsonb_typeof(names)is distinct from 'array'or jsonb_array_length(names)not between 1 and 64 or exists(select 1 from jsonb_array_elements_text(names)x where length(trim(x))not between 1 and 60 or x is null)or(select count(distinct trim(x))from jsonb_array_elements_text(names)x)<>jsonb_array_length(names)then raise exception 'Нужно 1–64 разных названия команд';end if;n:=jsonb_array_length(names);
for i in 1..n loop insert into public.bz_teams(game_id,position,name,token)values(g,i,trim(names->>(i-1)),gen_random_uuid()::text||gen_random_uuid()::text)on conflict(game_id,position)do update set name=excluded.name;end loop;delete from public.bz_teams where game_id=g and position>n;
if wanted<count_tasks then
if exists(select 1 from(select content from public.mg_task_copies where game_kind='birzha'and game_id=g order by length(code),code offset wanted)x where nullif(trim(content->>'condition'),'')is not null or cardinality(public.mg_image_ids(content))>0 or nullif(trim(content->>'title'),'')is not null or nullif(trim(content->>'key'),'')is not null or content->>'attachments'<>'optional' or coalesce(content->'module_config','{}')<>'{}')then raise exception 'Нельзя убрать заполненные задачи. Уменьшите число только пустых позиций';end if;
delete from public.mg_task_copies where game_kind='birzha'and game_id=g and code in(select code from public.mg_task_copies where game_kind='birzha'and game_id=g order by length(code),code offset wanted);
else i:=1;while count_tasks<wanted loop v_code:=i::text;i:=i+1;if exists(select 1 from public.mg_task_copies where game_kind='birzha'and game_id=g and mg_task_copies.code=v_code)then continue;end if;insert into public.mg_task_copies(game_kind,game_id,code,content)values('birzha',g,v_code,public.mg_validate('{"kind":"standard","condition":"","mode":"manual","key":""}'));count_tasks:=count_tasks+1;end loop;end if;
e:=public.bz_economy(coalesce(p->'economy',nullif(gg.economy,'{}')),n,wanted,v_minutes);
update public.bz_games set minutes=v_minutes,online=coalesce((p->>'online')::boolean,gg.online),economy=e where id=g;
update public.mg_workbenches set title=left(coalesce(nullif(trim(p->>'title'),''),nullif(title,'Математическая биржа: подготовка задач'),'Математическая биржа'),100)where id=g;
end $$;

-- Project one canonical win per team/task, ordered by receipt time, never by judging time.
create or replace function public.bz_ledger(g uuid)returns jsonb language sql stable set search_path=''as $$
with cfg as(select economy e,(select count(*)from public.bz_teams where game_id=g)::int n,public.bz_finished(g)is not null and not exists(select 1 from public.bz_answers where game_id=g and status='pending')final from public.bz_games where id=g),
firsts as(select distinct on(team_id,code)*from public.bz_answers where game_id=g and status='yes'order by team_id,code,received_at,seq),
wins as(select f.*,row_number()over(partition by code order by received_at,seq)::int ord,count(*)over(partition by code)::int solvers from firsts f),
cells as(select t.id team_id,cp.code,w.id answer_id,w.received_at,w.ord,w.solvers,coalesce((c.e->'prices'->>(least(c.n,coalesce(w.ord,1))-1))::int,0)*case when w.id is null then 0 else 1 end a,
coalesce((select count(*)from public.bz_answers q where q.game_id=g and q.team_id=t.id and q.code=cp.code and q.status='no'and(w.id is null or(q.received_at,q.seq)<(w.received_at,w.seq))),0)::int wrong,
(select count(*)from public.bz_answers q where q.game_id=g and q.team_id=t.id and q.code=cp.code and q.status='pending')::int pending,
(select count(*)from public.bz_answers q where q.game_id=g and q.team_id=t.id and q.code=cp.code and q.status<>'cancelled')::int attempts,
exists(select 1 from public.bz_investments i where i.game_id=g and i.team_id=t.id and i.code=cp.code and i.created_at<=w.received_at)invested,c.e,c.n,c.final
from public.bz_teams t cross join public.mg_task_copies cp cross join cfg c left join wins w on w.team_id=t.id and w.code=cp.code where t.game_id=g and cp.game_kind='birzha'and cp.game_id=g),
components as(select *,case when invested and(e->>'investments')::boolean then round(a*((e->>'multiplier')::numeric-1))::int else 0 end i,
case when final and n>1 and(e->>'rarity')::boolean and answer_id is not null and solvers<n then round((e->>'p0')::numeric*(case when solvers<=(e->>'unique_max')::int then(e->>'unique_percent')::numeric when solvers<=(e->>'rare_max')::int then(e->>'rare_percent')::numeric else 0 end)/100)::int else 0 end b,
case when(e->>'penalties')::boolean then wrong*(e->>'penalty')::int else 0 end f from cells)
select coalesce(jsonb_agg(jsonb_build_object('team_id',team_id,'code',code,'answer_id',answer_id,'received_at',received_at,'order',ord,'base',a,'investment',i,'rarity',b,'penalty',f,'total',a+i+b-f,'wrong',wrong,'pending',pending,'attempts',attempts,'status',case when pending>0 then 'pending'when answer_id is not null then 'yes'when wrong>0 then 'no'else 'empty'end)order by team_id,length(code),code),'[]')from components $$;
create or replace function public.bz_snapshot(g uuid)returns jsonb language plpgsql stable set search_path=''as $$
#variable_conflict use_column
declare ledger jsonb:=public.bz_ledger(g);e jsonb;teams jsonb;market jsonb;recent jsonb;n int;final boolean;begin
select economy into e from public.bz_games where id=g;select count(*)into n from public.bz_teams where game_id=g;final:=public.bz_finished(g)is not null and not exists(select 1 from public.bz_answers where game_id=g and status='pending');
with sums as(select t.id,t.name,t.position,coalesce(sum((x->>'base')::int),0)::int base,coalesce(sum((x->>'investment')::int),0)::int investment,coalesce(sum((x->>'rarity')::int),0)::int rarity,coalesce(sum((x->>'penalty')::int),0)::int penalty,coalesce(sum((x->>'total')::int),0)::int total,count(*)filter(where x->>'answer_id'is not null)::int solved,coalesce(sum((x->>'pending')::int),0)::int pending,coalesce(sum((x->>'attempts')::int),0)::int sent from public.bz_teams t left join lateral jsonb_array_elements(ledger)x on x->>'team_id'=t.id::text where t.game_id=g group by t.id),ranked as(select *,rank()over(order by total desc)::int rank from sums)select jsonb_agg(to_jsonb(r)order by rank,position)into teams from ranked r;
select coalesce(jsonb_agg(jsonb_build_object('code',cp.code,'solved',v.k,'closed',v.k=n,'price',case when v.k=n then null else(e->'prices'->>least(n-1,v.k))::int end)order by length(cp.code),cp.code),'[]')into market from public.mg_task_copies cp cross join lateral(select count(*)::int k from jsonb_array_elements(ledger)x where x->>'code'=cp.code and x->>'answer_id'is not null)v where cp.game_kind='birzha'and cp.game_id=g;
select coalesce(jsonb_agg(x order by(x->>'received_at')::timestamptz desc),'[]')into recent from(select x from jsonb_array_elements(ledger)x where x->>'answer_id'is not null order by(x->>'received_at')::timestamptz desc,(x->>'order')::int desc limit 8)v;
return jsonb_build_object('id',g,'kind','birzha','title',(select title from public.mg_workbenches where id=g),'teams',coalesce(teams,'[]'),'market',market,'recent',recent,'final',final,'pending',(select count(*)from public.bz_answers where game_id=g and status='pending'),'end',public.bz_finished(g),'economy',e);end $$;
create or replace function public.bz_state(g uuid,t text default '')returns jsonb language plpgsql stable security definer set search_path=''as $$
#variable_conflict use_column
declare gg public.bz_games;host boolean:=public.mg_host('birzha',g,t);me public.bz_teams;s jsonb;tasks jsonb;ledger jsonb;records jsonb;links jsonb;investments jsonb;teams jsonb;recent jsonb;archived boolean;insight boolean;active_minutes numeric;begin
select *into gg from public.bz_games where id=g;if not found then raise exception 'Откройте существующую ссылку ведущего для настройки биржи';end if;
if t<>''and not host then select *into me from public.bz_teams where game_id=g and token=t;if not found then raise exception 'Ссылка команды недействительна';end if;end if;
select result,mg_lifecycle.archived into s,archived from public.mg_lifecycle where game_kind='birzha'and game_id=g;if not coalesce(archived,false)then s:=public.bz_snapshot(g);end if;
select jsonb_agg(case when host or x->>'id'=me.id::text then x else x-'base'-'investment'-'rarity'-'penalty'end order by(x->>'rank')::int,(x->>'position')::int)into teams from jsonb_array_elements(s->'teams')x;
select coalesce(jsonb_agg(x-'investment'-'rarity'-'penalty'-'total'-'wrong'-'pending'-'attempts'-'answer_id'),'[]')into recent from jsonb_array_elements(s->'recent')x;
if not coalesce(archived,false)then
select coalesce(jsonb_agg(jsonb_build_object('code',code,'content',case when host then content when me.id is not null and gg.started_at is not null then public.mg_public_task(content)else null end)order by length(code),code),'[]')into tasks from public.mg_task_copies where game_kind='birzha'and game_id=g;
select coalesce(jsonb_agg(x),'[]')into ledger from jsonb_array_elements(public.bz_ledger(g))x where host or x->>'team_id'=me.id::text;
select coalesce(jsonb_agg(to_jsonb(q)-'game_id'order by received_at,seq),'[]')into records from public.bz_answers q where game_id=g and(host or team_id=me.id);
select coalesce(jsonb_agg(to_jsonb(i)-'game_id'order by created_at),'[]')into investments from public.bz_investments i where game_id=g and(host or team_id=me.id);
end if;
if host then select jsonb_agg(jsonb_build_object('id',id,'name',name,'token',token)order by position)into links from public.bz_teams where game_id=g;end if;
active_minutes:=extract(epoch from(coalesce(gg.pause_at,public.bz_finished(g),clock_timestamp())-gg.started_at))/60-coalesce((select sum(extract(epoch from((p->>'end')::timestamptz-(p->>'start')::timestamptz))/60)from jsonb_array_elements(gg.pauses)p where p->>'end'is not null),0);
insight:=gg.started_at is not null and(gg.economy->>'insight')::boolean and active_minutes>=gg.minutes-(gg.economy->>'insight_lead')::numeric;
return(s-'economy')||jsonb_build_object('teams',teams,'recent',recent,'host',host,'warnings',case when host then public.bz_warnings(gg.economy,(select count(*)::int from public.bz_teams where game_id=g),(select count(*)::int from public.mg_task_copies where game_kind='birzha'and game_id=g))else '[]'::jsonb end,'me',case when me.id is not null then jsonb_build_object('id',me.id,'name',me.name)end,'online',gg.online,'minutes',gg.minutes,'start',gg.started_at,'end',gg.ends_at,'finished_at',public.bz_finished(g),'paused',gg.pause_at is not null,'pause_at',gg.pause_at,'now',clock_timestamp(),'archived',coalesce(archived,false),'tasks',coalesce(tasks,'[]'),'ledger',coalesce(ledger,'[]'),'records',coalesce(records,'[]'),'investments',coalesce(investments,'[]'),'links',coalesce(links,'[]'),'economy',case when host then gg.economy else gg.economy-'prices'-'unique_max'-'rare_max'-'unique_percent'-'rare_percent'end,'markers_left',case when me.id is not null then greatest(0,(gg.economy->>'markers')::int-(select count(*)from public.bz_investments where game_id=g and team_id=me.id))end,'insight',case when insight then jsonb_build_object('rare',(select coalesce(jsonb_agg(x->>'code'),'[]')from jsonb_array_elements(s->'market')x where not(x->>'closed')::boolean and(x->>'solved')::int<=(gg.economy->>'insight_popularity')::int),'expensive',(select coalesce(jsonb_agg(x->>'code'),'[]')from jsonb_array_elements(s->'market')x where not(x->>'closed')::boolean and(x->>'price')::int>=(gg.economy->>'insight_price')::int))end,'events',case when host and not coalesce(archived,false)then(select coalesce(jsonb_agg(to_jsonb(e)-'game_id'order by id),'[]')from public.bz_events e where game_id=g)else '[]'::jsonb end);
end $$;

create or replace function public.bz_api(op text,game uuid default null,token text default '',payload jsonb default '{}')returns jsonb language plpgsql security definer set search_path=''as $$
#variable_conflict use_column
declare ts timestamptz:=clock_timestamp();gg public.bz_games;host boolean;tm public.bz_teams;r jsonb;c jsonb;e jsonb;sub public.bz_answers;pid uuid;v_code text;answer text;files jsonb;solution jsonb;st text;before_status text;begin
if op='preview'then e:=public.bz_economy(payload->'economy',(payload->>'teams')::int,(payload->>'count')::int,(payload->>'minutes')::int);return jsonb_build_object('economy',e,'warnings',public.bz_warnings(e,(payload->>'teams')::int,(payload->>'count')::int));end if;
if op='recommend'then e:=public.bz_economy(public.bz_recommend((payload->>'teams')::int,(payload->>'count')::int,(payload->>'minutes')::int,(payload->>'expected')::numeric,coalesce(payload->>'profile','balanced'),coalesce((payload->>'p0')::int,20)),(payload->>'teams')::int,(payload->>'count')::int,(payload->>'minutes')::int);return jsonb_build_object('economy',e,'warnings',public.bz_warnings(e,(payload->>'teams')::int,(payload->>'count')::int));end if;
if op='create'then r:=public.mg_tasks('birzha',null,'','create');game:=(r->>'id')::uuid;perform public.bz_configure(game,payload);return r||'{"kind":"birzha"}';end if;
if not exists(select 1 from public.mg_workbenches where id=game)then raise exception 'Игра не найдена';end if;host:=public.mg_host('birzha',game,token);
if op='state'and exists(select 1 from public.bz_games where id=game)then return public.bz_state(game,token);end if;
perform 1 from public.mg_workbenches where id=game for update;
if not exists(select 1 from public.bz_games where id=game)then if not host then raise exception 'Нужна ссылка ведущего';end if;perform public.bz_configure(game,'{}');end if;
select *into gg from public.bz_games where id=game;if not host then select *into tm from public.bz_teams where game_id=game and bz_teams.token=bz_api.token;if not found then raise exception 'Нет доступа';end if;end if;
if op='state'then return public.bz_state(game,token);end if;
if exists(select 1 from public.mg_lifecycle where game_kind='birzha'and game_id=game and archived)then raise exception 'Подробные данные игры уже очищены';end if;
if op in('configure','start','pause','resume','finish','review','return','paper')and not host then raise exception 'Нужна ссылка ведущего';end if;
if op='configure'then perform public.bz_configure(game,payload);
elsif op='start'then
if gg.started_at is not null then raise exception 'Игра уже запускалась';end if;
if gg.online and exists(select 1 from public.mg_task_copies where game_kind='birzha'and game_id=game and nullif(trim(content->>'condition'),'')is null and cardinality(public.mg_image_ids(content))=0)then raise exception 'Заполните условия задач или выберите ответы на бумаге';end if;
select public.bz_economy(gg.economy,(select count(*)::int from public.bz_teams where game_id=game),(select count(*)::int from public.mg_task_copies where game_kind='birzha'and game_id=game),gg.minutes)into e;
if not coalesce((payload->>'confirmed')::boolean,false)then raise exception 'Подтвердите шкалу цен и параметры экономики';end if;
update public.bz_games set economy=e,started_at=ts,ends_at=ts+make_interval(mins=>minutes)where id=game;
elsif op='pause'then if not public.bz_accepts(game,ts)then raise exception 'Игра сейчас не идёт';end if;update public.bz_games set pause_at=ts,pauses=pauses||jsonb_build_array(jsonb_build_object('start',ts))where id=game;
elsif op='resume'then if gg.pause_at is null or gg.ended_at is not null then raise exception 'Игра не на паузе';end if;update public.bz_games set ends_at=ends_at+(ts-pause_at),pause_at=null,pauses=jsonb_set(pauses,array[(jsonb_array_length(pauses)-1)::text,'end'],to_jsonb(ts))where id=game;
elsif op='finish'then if gg.started_at is null then raise exception 'Игра ещё не началась';end if;update public.bz_games set ended_at=coalesce(ended_at,least(ts,case when pause_at is null then ends_at else ts end)),pauses=case when pause_at is not null then jsonb_set(pauses,array[(jsonb_array_length(pauses)-1)::text,'end'],to_jsonb(ts))else pauses end,pause_at=null where id=game;
elsif op in('submit','paper','invest')then
pid:=(payload->>'id')::uuid;if pid is null then raise exception 'Нужен идентификатор действия';end if;
if op='paper'or(op='invest'and host and not gg.online)then if gg.online then raise exception 'В режиме онлайн ответ отправляет команда';end if;select *into tm from public.bz_teams where game_id=game and id=(payload->>'team')::uuid;if not found then raise exception 'Нет команды';end if;
elsif host then raise exception 'Используйте индивидуальную ссылку команды';end if;
-- Recover retries before checking time, pause, or the now-solved task.
if op='invest'and exists(select 1 from public.bz_investments where id=pid and game_id=game and team_id=tm.id)or op<>'invest'and exists(select 1 from public.bz_answers where id=pid and game_id=game and team_id=tm.id)then return public.bz_state(game,token);end if;
if not public.bz_accepts(game,ts)then raise exception 'Приём ответов и инвестиций закрыт';end if;if op<>'paper'and not gg.online and op<>'invest'then raise exception 'Сдайте решение на листочке ведущему';end if;
v_code:=payload->>'code';select content into c from public.mg_task_copies where game_kind='birzha'and game_id=game and mg_task_copies.code=v_code;if not found then raise exception 'Нет задачи';end if;
if exists(select 1 from public.bz_answers where game_id=game and team_id=tm.id and bz_answers.code=v_code and status in('yes','pending'))then raise exception 'Задача решена или ответ ещё проверяется';end if;
if op='invest'then
if not(gg.economy->>'investments')::boolean then raise exception 'Инвестиции отключены';end if;if(select count(*)from public.bz_investments where game_id=game and team_id=tm.id)>=(gg.economy->>'markers')::int then raise exception 'Маркеры закончились';end if;
insert into public.bz_investments values(pid,game,tm.id,v_code,ts);
else
answer:=coalesce(payload->>'answer','');files:=coalesce(payload->'files','[]');solution:=nullif(payload->'solution','null');
if length(answer)>6000 or(op<>'paper'and nullif(trim(answer),'')is null and solution is null and jsonb_array_length(files)=0)then raise exception 'Добавьте ответ, решение или файл';end if;
perform public.mg_bind_files('birzha',game,tm.id,v_code,pid,files,case when op='paper'then 'optional'else c->>'attachments'end);
if op='paper'then st:=payload->>'status';if st not in('yes','no')or st is null then raise exception 'Выберите верно/неверно';end if;
elsif c->>'kind'='cutting'and solution is not null then st:=public.mg_cut_check(c->'module_config',solution);
elsif c->>'mode'='manual'or nullif(trim(answer),'')is null then st:='pending';else st:=case when public.od_normal(answer,c->>'mode')is null then 'pending'when public.od_normal(answer,c->>'mode')=any(select public.od_normal(x,c->>'mode')from unnest(string_to_array(c->>'key','|'))x)then 'yes'else 'no'end;end if;
insert into public.bz_answers(id,game_id,team_id,code,received_at,answer,solution,files,status)values(pid,game,tm.id,v_code,ts,answer,solution,files,st);
end if;
elsif op in('review','return')then
select *into sub from public.bz_answers where id=(payload->>'id')::uuid and game_id=game for update;if not found then raise exception 'Нет отправленного ответа';end if;st:=case when op='return'then 'cancelled'else payload->>'status'end;if st not in('yes','no','pending','cancelled')or st is null then raise exception 'Неверный статус';end if;
update public.bz_answers set status=st,note=left(coalesce(payload->>'note',''),1000)where id=sub.id;
insert into public.bz_events(game_id,action,data)values(game,'review',jsonb_build_object('answer',sub.id,'team',sub.team_id,'code',sub.code,'from',sub.status,'to',st,'note',left(coalesce(payload->>'note',''),1000)));
else raise exception 'Неизвестное действие';end if;
update public.mg_lifecycle set activity_at=now(),finished_at=public.bz_finished(game)where game_kind='birzha'and game_id=game;
return public.bz_state(game,token);end $$;

create or replace function public.bz_export(g uuid,t text)returns jsonb language plpgsql stable security definer set search_path=''as $$declare s jsonb;begin
if not public.mg_host('birzha',g,t)then raise exception 'Нужна ссылка ведущего';end if;s:=public.bz_state(g,t);
return jsonb_build_object('title',s->'title','final',s->'final','teams',(select jsonb_agg(jsonb_build_object('Место',x->'rank','Команда',x->>'name','Основные',x->'base','Инвестиции',x->'investment','Редкость',x->'rarity','Штрафы',x->'penalty','Итого',x->'total','Решено',x->'solved','Отправлено',x->'sent','На проверке',x->'pending'))from jsonb_array_elements(s->'teams')x),'ledger',s->'ledger','market',s->'market','events',s->'events','economy',s->'economy');end $$;

-- Reuse the existing Edge uploader, file metadata/binding and scheduled purge.
create or replace function public.bz_files(op text,g uuid,t text,p jsonb)returns jsonb language plpgsql set search_path=''as $$
#variable_conflict use_column
declare host boolean:=public.mg_host('birzha',g,t);tm uuid;r public.mg_files;fid uuid;task jsonb;gg public.bz_games;begin
select *into strict gg from public.bz_games where id=g;select id into tm from public.bz_teams where game_id=g and token=t;if not host and(tm is null or not gg.online)then raise exception 'Нет доступа';end if;
if op='upload'then perform 1 from public.mg_workbenches where id=g for update;if not public.bz_accepts(g,clock_timestamp())then raise exception 'Приём файлов закрыт';end if;if host then raise exception 'Используйте ссылку команды';end if;
select content into task from public.mg_task_copies where game_kind='birzha'and game_id=g and code=p->>'code';if task is null or task->>'attachments'='forbidden'or exists(select 1 from public.bz_answers where game_id=g and team_id=tm and code=p->>'code'and status in('yes','pending'))then raise exception 'Вложения запрещены или задача недоступна';end if;
if coalesce(p->>'mime','')not in('image/jpeg','image/png','image/heic','image/heif','application/pdf')then raise exception 'Неверный формат';end if;if(select coalesce(sum(size),0)from public.mg_files where game_kind='birzha'and game_id=g and team_id=tm and answer_id is null and created_at>now()-interval '1 day')+coalesce((p->>'size')::int,0)>62914560 then raise exception 'Слишком много неотправленных файлов';end if;
fid:=gen_random_uuid();insert into public.mg_files(id,game_kind,game_id,team_id,task_code,name,mime,size,path)values(fid,'birzha',g,tm,p->>'code',left(coalesce(p->>'name','file'),200),p->>'mime',(p->>'size')::int,'birzha/'||g||'/'||fid)returning *into r;return to_jsonb(r);end if;
select *into r from public.mg_files where id=(p->>'id')::uuid and game_kind='birzha'and game_id=g for update;if not found or not(host or r.team_id=tm)or r.expires_at is not null then raise exception 'Нет доступа к файлу';end if;
if op='ready'then update public.mg_files set ready=true where id=r.id;elsif op='get'then if not r.ready then raise exception 'Файл не загружен';end if;elsif op='discard'then if r.answer_id is not null then raise exception 'Нельзя удалить отправленный файл';end if;update public.mg_files set expires_at=now()where id=r.id;else raise exception 'Неизвестное действие';end if;return to_jsonb(r);end $$;

-- Narrow adapters; all branches for other games are kept byte-for-byte.
do $$declare src text;updated text;sig text;begin
src:=pg_get_functiondef('public.mg_tasks(text,uuid,text,text,jsonb)'::regprocedure);if position('bz_games'in src)=0 then
updated:=replace(src,$s$else false end);$s$,$r$else exists(select 1 from public.bz_games where id=g and started_at is not null)end);$r$);
updated:=replace(updated,$s$if op<>'save'then$s$,$r$if k='birzha'and exists(select 1 from public.bz_games where id=g and started_at is not null)then raise exception 'Задачи зафиксированы после старта';end if;if op<>'save'then$r$);if updated=src then raise exception 'Unexpected mg_tasks';end if;execute updated;end if;
src:=pg_get_functiondef('public.mg_finished(text,uuid)'::regprocedure);if position('bz_finished'in src)=0 then updated:=regexp_replace(src,'\mbegin\M', $r$begin if k='birzha'then return public.bz_finished(g);end if;$r$,'i');execute updated;end if;
src:=pg_get_functiondef('public.mg_public_result(text,uuid)'::regprocedure);if position('bz_snapshot'in src)=0 then updated:=regexp_replace(src,'\mbegin\M',$r$begin if k='birzha'and exists(select 1 from public.bz_games where id=g)then return public.bz_snapshot(g);end if;$r$,'i');execute updated;end if;
src:=pg_get_functiondef('public.mg_remove(text,uuid,boolean)'::regprocedure);if position('bz_answers'in src)=0 then updated:=regexp_replace(src,'\mbegin\M',$r$begin if k='birzha'then delete from public.bz_answers where game_id=g;delete from public.bz_events where game_id=g;delete from public.bz_investments where game_id=g;end if;$r$,'i');execute updated;end if;
src:=pg_get_functiondef('public.mg_cleanup()'::regprocedure);if position('bz_games'in src)=0 then updated:=replace(src,'else draft:=true;','else draft:=not exists(select 1 from public.bz_games where id=l.game_id and started_at is not null);');if updated=src then raise exception 'Unexpected cleanup';end if;execute updated;end if;
src:=pg_get_functiondef('public.mg_lifecycle_api(text,uuid,text,text)'::regprocedure);if position('bz_export'in src)=0 then updated:=regexp_replace(src,'\mbegin\M',$r$begin if k='birzha'and op='results'and exists(select 1 from public.bz_games where id=g)then return public.bz_export(g,t);end if;$r$,'i');execute updated;end if;
src:=pg_get_functiondef('public.mg_files_access(text,text,uuid,text,jsonb)'::regprocedure);if position('bz_files'in src)=0 then updated:=regexp_replace(src,'\mbegin\M',$r$begin if k='birzha'and op in('upload','ready','get','discard')then return public.bz_files(op,g,t,p);end if;$r$,'i');execute updated;end if;
src:=pg_get_functiondef('public.mg_image_can_read(uuid,text,uuid,text)'::regprocedure);if position('bz_state'in src)=0 then updated:=replace(src,$s$if exists(select 1 from public.ng_games$s$,$r$if k='birzha'and exists(select 1 from public.bz_teams where game_id=g and token=t)and exists(select 1 from public.bz_games where id=g and started_at is not null)then s:=public.bz_state(g,t);
elsif exists(select 1 from public.ng_games$r$);if updated=src then raise exception 'Unexpected image reader';end if;execute updated;end if;
src:=pg_get_functiondef('public.mg_templates(text,jsonb)'::regprocedure);if position('bz_configure'in src)=0 then
updated:=replace(src,$s$else select jsonb_build_object('title',w.title)into v_settings from public.mg_workbenches w where id=gid;end case;$s$,$r$else select jsonb_build_object('title',w.title)||coalesce((select jsonb_build_object('minutes',b.minutes,'online',b.online,'economy',b.economy,'names',(select jsonb_agg(name order by position)from public.bz_teams where game_id=gid))from public.bz_games b where id=gid),'{}')into v_settings from public.mg_workbenches w where id=gid;end case;$r$);
updated:=replace(updated,$s$update public.mg_workbenches set title=v_title where id=gid;end case;$s$,$r$update public.mg_workbenches set title=v_title where id=gid;perform public.bz_configure(gid,v_settings||jsonb_build_object('count',greatest(1,jsonb_array_length(tmpl.tasks))));end case;$r$);
if updated=src then raise exception 'Unexpected scenario adapter';end if;execute updated;end if;
end $$;
-- Existing session/task lock is authoritative even if an old browser has the editor open.
create or replace function public.bz_task_guard()returns trigger language plpgsql set search_path=''as $$begin if new.game_kind='birzha'and exists(select 1 from public.bz_games where id=new.game_id and started_at is not null)then raise exception 'Задачи зафиксированы после старта';end if;return new;end $$;
create trigger bz_task_frozen before insert or update on public.mg_task_copies for each row execute function public.bz_task_guard();
-- No direct access or helper RPCs; capabilities are validated by the three public entry points.
revoke all on function public.bz_recommend(int,int,int,numeric,text,int),public.bz_economy(jsonb,int,int,int),public.bz_warnings(jsonb,int,int),public.bz_finished(uuid),public.bz_accepts(uuid,timestamptz),public.bz_configure(uuid,jsonb),public.bz_ledger(uuid),public.bz_snapshot(uuid),public.bz_state(uuid,text),public.bz_api(text,uuid,text,jsonb),public.bz_export(uuid,text),public.bz_files(text,uuid,text,jsonb),public.bz_task_guard()from public,anon,authenticated;
grant execute on function public.bz_api(text,uuid,text,jsonb),public.bz_export(uuid,text)to anon,authenticated;
commit;
