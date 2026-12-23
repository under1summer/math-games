-- Apply after tour-games.sql. No changes to saved scenarios or initial cells.
begin;
create table if not exists public.tg_recolors(
 play uuid primary key references public.tg_plays(id) on delete cascade,
 requested int check(requested between 1 and 4),
 outcome text check(outcome in ('waiting','approved','rejected','void')),
 events jsonb not null default '[]'
);
alter table public.tg_recolors enable row level security;
revoke all on public.tg_recolors from public,anon,authenticated;

create or replace function public.tg_void_color() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 update public.tg_recolors set outcome='void',
 events=events||jsonb_build_array(jsonb_build_object('action','void','at',clock_timestamp()))
 where play=new.id and outcome='waiting';
 return new;
end $$;
revoke all on function public.tg_void_color() from public,anon,authenticated;
create or replace trigger tg_void_color after update of status on public.ng_submissions
 for each row when(old.status='yes' and new.status<>'yes') execute function public.tg_void_color();

create or replace function public.tg_soup_api(op text,game uuid,token text,payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 gg public.ng_games; sub public.ng_submissions; p public.tg_plays; r public.tg_recolors;
 state jsonb; records jsonb; col int; actor boolean; tid uuid; stamp timestamptz;
begin
 if op in ('request_color','approve_color','reject_color','set_color') then
  select * into gg from public.ng_games where id=game and kind='soup' for update;
  if not found or gg.started_at is null or exists(select 1 from public.ng_lifecycle where game_id=game and archived)
    then raise exception 'Игра недоступна'; end if;
  actor:=public.ng_host('soup',game,token);
  if op='request_color' then
   select t.id into tid from public.ng_teams t where t.game_id=game and t.token=tg_soup_api.token;
   if tid is null or not gg.online or actor then raise exception 'Нужна ссылка команды'; end if;
  elsif actor is not true then raise exception 'Нужна ссылка ведущего'; end if;
  select * into sub from public.ng_submissions s where s.game_id=game and s.id=(payload->>'id')::uuid
    and s.status='yes' and (actor or s.team_id=tid);
  if not found then raise exception 'Перекрасить можно только клетку за верный ответ'; end if;
  select * into strict p from public.tg_plays where id=sub.id and game_id=game and team_id=sub.team_id;
  select * into r from public.tg_recolors where play=p.id;
  stamp:=clock_timestamp();
  if op='request_color' then
   if gg.closed or gg.ends_at<=stamp or stamp>=sub.received_at+interval '3 minutes'
     then raise exception 'Время для запроса истекло'; end if;
   if exists(select 1 from public.tg_recolors rc join public.ng_submissions s on s.id=rc.play
     where s.game_id=game and s.team_id=sub.team_id and s.code=sub.code and rc.requested is not null)
     then raise exception 'Запрос по этой задаче уже был отправлен'; end if;
  end if;
  if op in ('approve_color','reject_color') then
   if r.outcome is distinct from 'waiting' then raise exception 'Запрос уже закрыт'; end if;
   col:=r.requested;
   r.outcome:=case when op='approve_color' then 'approved' else 'rejected' end;
  else
   col:=(payload->>'color')::int;
   if col is null or col not between 1 and 4 or col=p.color then raise exception 'Выберите другой цвет'; end if;
   if op='request_color' then
    r.requested:=col; r.outcome:='waiting';
   elsif r.outcome='waiting' then
    r.outcome:=case when col=r.requested then 'approved' else 'void' end;
   end if;
  end if;
  if p.color is distinct from (payload->>'from')::int then raise exception 'Цвет изменился. Обновите поле'; end if;
  if op in ('approve_color','set_color') then update public.tg_plays set color=col where id=p.id; end if;
  insert into public.tg_recolors(play,requested,outcome,events) values
   (p.id,r.requested,r.outcome,coalesce(r.events,'[]'::jsonb)||jsonb_build_array(
     jsonb_build_object('action',op,'at',stamp,'from',p.color,'to',col)))
  on conflict(play) do update set requested=excluded.requested,outcome=excluded.outcome,events=excluded.events;
  state:=public.ng_state(game,token);
 else
  if op is null or op='create' or not exists(select 1 from public.ng_games where id=game and kind='soup')
   then raise exception 'Нужна игра «Первичный бульон»'; end if;
  state:=public.ng_api(op,game,token,payload);
 end if;
 if state->>'archived'='true' or state->'records' is null then return state; end if;
 -- Only enrich records already authorised by ng_state.
 select coalesce(jsonb_agg(q.item||jsonb_build_object('paint',jsonb_build_object(
   'cell',p1.cell,'color',p1.color,'outcome',rc.outcome,'requested',rc.requested,
   'events',coalesce(rc.events,'[]'::jsonb),'used',exists(
    select 1 from public.tg_recolors prior_rc join public.ng_submissions prev on prev.id=prior_rc.play
    where prev.game_id=game and prev.team_id=p1.team_id and prev.code=q.item->>'code' and prior_rc.requested is not null
   ))) order by q.ord),'[]'::jsonb) into records
 from jsonb_array_elements(state->'records') with ordinality as q(item,ord)
 left join public.tg_plays p1 on p1.id=(q.item->>'id')::uuid and p1.game_id=game
 left join public.tg_recolors rc on rc.play=p1.id;
 return state||jsonb_build_object('records',records,'soupColors',true);
end $$;
revoke all on function public.tg_soup_api(text,uuid,text,jsonb) from public;
grant execute on function public.tg_soup_api(text,uuid,text,jsonb) to anon,authenticated;
notify pgrst,'reload schema';
commit;
