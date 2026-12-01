-- Disposable fixtures; roll back every game and answer.
begin;
create function pg_temp.tg_fixture(k text)returns jsonb language plpgsql as $$declare r jsonb;s jsonb;begin r:=public.ng_api('create',null,'',jsonb_build_object('kind',k,'online',false,'names','["QA A","QA B"]'::jsonb));s:=public.ng_api('start',(r->>'id')::uuid,r->>'hostToken');return r||jsonb_build_object('team',(s->'teams'->0->>'id'),'teamToken',s->'links'->0->>'token');end $$;
create function pg_temp.tg_send(f jsonb,c text,v text default 'yes',extra jsonb default '{}')returns uuid language plpgsql as $$declare id uuid:=gen_random_uuid();begin perform public.ng_api('submit',(f->>'id')::uuid,f->>'hostToken',jsonb_build_object('id',id,'team',f->>'team','code',c,'answer','На листочке','verdict',v)||extra);return id;end $$;
create function pg_temp.tg_reject(f jsonb,op text,p jsonb,token text default null)returns void language plpgsql as $$begin begin perform public.ng_api(op,(f->>'id')::uuid,coalesce(token,f->>'hostToken'),p);exception when others then return;end;raise exception 'Expected rejection: % %',op,p;end $$;
do $$
declare f jsonb;b jsonb;r jsonb;g uuid;team uuid;id uuid;id2 uuid;fl jsonb;last_id uuid;c int;i int;correct text[];targets int[];seen text[]:='{}';begin
assert public.tg_five_score(array['1','2','3','4','5'],false)=22,'overlapping 5/4/3 lines';assert public.tg_five_score(array['1','2','3','4','5'],true)=27,'optional single-cell bonus';assert public.tg_five_score(array['1','7','13'],false)=3,'diagonal';assert public.tg_five_score(array['5','9','13','17'],false)=10,'reverse diagonal';assert public.tg_five_score(array['1','2','4','5'],false)=0,'gaps break lines';
f:=pg_temp.tg_fixture('five');g:=(f->>'id')::uuid;team:=(f->>'team')::uuid;assert(public.tg_board(g,team)->>'credits')::int=2;
perform public.ng_api('choose',g,f->>'hostToken',jsonb_build_object('team',team,'code','1'));perform public.ng_api('choose',g,f->>'hostToken',jsonb_build_object('team',team,'code','1'));perform public.ng_api('choose',g,f->>'hostToken',jsonb_build_object('team',team,'code','2'));
perform pg_temp.tg_reject(f,'choose',jsonb_build_object('team',team,'code','3'));perform pg_temp.tg_reject(f,'submit',jsonb_build_object('id',gen_random_uuid(),'team',team,'code','3','answer','x'));
id:=pg_temp.tg_send(f,'1','no');assert(public.tg_board(g,team)->>'credits')::int=2,'wrong answers also unlock two tasks';id2:=pg_temp.tg_send(f,'2','pending');assert(public.tg_board(g,team)->>'credits')::int=4;
perform public.ng_api('choose',g,f->>'hostToken',jsonb_build_object('team',team,'code','3'));perform pg_temp.tg_reject(f,'submit',jsonb_build_object('id',gen_random_uuid(),'team',team,'code','1','answer','x'));
r:=public.ng_api('create',null,'','{"kind":"five","online":false,"batch_after":2,"single_bonus":false}');g:=(r->>'id')::uuid;b:=public.ng_api('start',g,r->>'hostToken');team:=(b->'teams'->0->>'id')::uuid;f:=r||jsonb_build_object('team',team);perform public.ng_api('choose',g,r->>'hostToken',jsonb_build_object('team',team,'code','1'));perform public.ng_api('choose',g,r->>'hostToken',jsonb_build_object('team',team,'code','2'));perform pg_temp.tg_send(f,'1');assert(public.tg_board(g,team)->>'credits')::int=0;perform pg_temp.tg_send(f,'2');assert(public.tg_board(g,team)->>'credits')::int=4,'block of four after two submissions';
-- Flood fill: no diagonal connection and no row wrapping; use largest, not sum of islands.
fl:=(select jsonb_agg(case when n in(1,2,12)then 1 when n in(20,21)then 2 when n in(30,31)then 3 when n=100 then 4 else 0 end order by n)from generate_series(1,100)n);
assert public.tg_soup_score(fl)->'areas'='[3,1,1,1]';assert(public.tg_soup_score(fl)->>'total')::int=3;
f:=pg_temp.tg_fixture('soup');g:=(f->>'id')::uuid;team:=(f->>'team')::uuid;
assert jsonb_array_length(public.tg_board(g,team)->'field')=100;
perform pg_temp.tg_reject(f,'submit',jsonb_build_object('id',gen_random_uuid(),'team',team,'code','1','answer','x','cell',1,'color',2));
id:=pg_temp.tg_send(f,'1','pending','{"cell":2,"color":1}');assert public.tg_board(g,team)->'field'->1='-2';perform pg_temp.tg_reject(f,'submit',jsonb_build_object('id',gen_random_uuid(),'team',team,'code','2','answer','x','cell',2,'color',2));
perform public.ng_api('review',g,f->>'hostToken',jsonb_build_object('id',id,'status','yes'));assert public.tg_board(g,team)->'field'->1='1';perform public.ng_api('review',g,f->>'hostToken',jsonb_build_object('id',id,'status','no'));assert public.tg_board(g,team)->'field'->1='-1';perform public.ng_api('return',g,f->>'hostToken',jsonb_build_object('id',id));assert public.tg_board(g,team)->'field'->1='0';
-- Spectrum: skip all previously answered cells; same final fallback as source example.
assert public.tg_targets(array(select generate_series(2,21)),1,3)=array[4,19];assert public.tg_targets(array[2,5,9,15],1,2)=array[5,9];assert public.tg_targets(array[8],1,3)=array[8];assert public.tg_targets(array[2,10],1,3)=array[2];
f:=pg_temp.tg_fixture('spectrum');g:=(f->>'id')::uuid;team:=(f->>'team')::uuid;b:=public.tg_board(g,team);assert b->>'current'='1'and(b->>'step')::int=2;
perform pg_temp.tg_reject(f,'submit',jsonb_build_object('id',gen_random_uuid(),'team',team,'code','2','answer','x'));id:=pg_temp.tg_send(f,'1');b:=public.tg_board(g,team);assert(b->>'step')::int=3 and b->'targets'='[4,19]';
perform pg_temp.tg_reject(f,'choose',jsonb_build_object('team',team,'code','2'));perform public.ng_api('choose',g,f->>'hostToken',jsonb_build_object('team',team,'code','4'));id2:=pg_temp.tg_send(f,'4','no');assert(public.tg_board(g,team)->>'step')::int=2;
perform pg_temp.tg_reject(f,'review',jsonb_build_object('id',id,'status','no'));perform public.ng_api('return',g,f->>'hostToken',jsonb_build_object('id',id2));perform public.ng_api('review',g,f->>'hostToken',jsonb_build_object('id',id,'status','no'));b:=public.tg_board(g,team);assert(b->>'step')::int=1 and b->'current'='null'::jsonb,'changing latest clears unused next move';
-- Play the full circle with valid choices and ensure every color bonus is awarded once.
f:=pg_temp.tg_fixture('spectrum');g:=(f->>'id')::uuid;team:=(f->>'team')::uuid;
for i in 1..21 loop b:=public.tg_board(g,team);c:=(b->>'current')::int;if c is null then c:=(b->'targets'->>0)::int;perform public.ng_api('choose',g,f->>'hostToken',jsonb_build_object('team',team,'code',c::text));end if;perform pg_temp.tg_send(f,c::text);end loop;
b:=public.tg_board(g,team);assert(b->>'total')::int=176,'45 base + 131 bonuses';assert(b->>'finished')::boolean;
assert not has_table_privilege('anon','public.tg_plays','SELECT');assert not has_table_privilege('anon','public.tg_moves','SELECT');assert not has_function_privilege('anon','public.tg_board(uuid,uuid)','EXECUTE');
b:=public.ng_state(g,f->>'teamToken');assert not exists(select 1 from jsonb_array_elements(b->'tasks')x where x->'content'?'key');assert public.ng_state(g,'')->'records'='[]';
end $$;
rollback;
select 'PASS: new game scores, choices, paper review, route corrections and access isolation' as result;
