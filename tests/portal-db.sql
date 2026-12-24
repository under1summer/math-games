
begin;
do $test$
declare created jsonb;g uuid;h text;r jsonb;code text;p jsonb;a jsonb;b jsonb;t1 uuid;t2 uuid;tid uuid;v int;member uuid;u1 uuid:=gen_random_uuid();u2 uuid:=gen_random_uuid();u3 uuid:=gen_random_uuid();scenario uuid;copied uuid;denied boolean;counts int[];orig_tokens jsonb;new_tokens jsonb;launch jsonb;
begin
created:=public.ab_api('create',null,'','{"title":"PORTAL TEST — rollback"}');g:=(created->>'id')::uuid;h:=created->>'hostToken';p:=jsonb_build_object('kind','ab','game',g,'host',h);
r:=public.mg_room_api('host',p);code:=r->>'code';if length(code)<>6 then raise exception 'room code length';end if;
select jsonb_agg(token order by position)into orig_tokens from public.ab_teams where game_id=g;
r:=public.mg_room_api('roster',p||'{"count":3}');if jsonb_array_length(r->'teams')<>3 then raise exception 'roster';end if;
if(select themes from public.ab_games where id=g)<>5 then raise exception 'roster changed field';end if;
r:=public.mg_room_api('pins',p);t1:=(r->'pins'->0->>'team')::uuid;t2:=(r->'pins'->1->>'team')::uuid;
a:=public.mg_room_api('join',jsonb_build_object('code',code,'ticket',repeat('a',64),'name','Pupil 1','team',t1,'pin','not-a-pin'));if a->>'error'is null then raise exception 'wrong PIN accepted';end if;
a:=public.mg_room_api('join',jsonb_build_object('code',code,'ticket',repeat('a',64),'name','Pupil 1','team',t1,'pin',r->'pins'->0->>'pin'));if a->'access'<>'null'::jsonb or not(a->>'waiting')::boolean then raise exception 'early token leak';end if;
a:=public.mg_room_api('join',jsonb_build_object('code',code,'ticket',repeat('a',64),'name','Someone','team',t2,'pin',r->'pins'->1->>'pin'));if a->>'name'<>'Pupil 1'then raise exception 'ticket switched identity';end if;
perform public.mg_room_api('open',p);a:=public.mg_room_api('resume',jsonb_build_object('code',code,'ticket',repeat('a',64)));if a->'access'->>'team' is null then raise exception 'missing admitted token';end if;
if a->'access'->>'team'<>(select token from public.ab_teams where id=t1)then raise exception 'wrong team access';end if;
select jsonb_agg(token order by position)into new_tokens from public.ab_teams where game_id=g;if orig_tokens<>new_tokens then raise exception 'legacy tokens changed';end if;
b:=public.mg_room_api('join',jsonb_build_object('code',code,'ticket',repeat('b',64),'name','Late pupil','team',t2,'pin',r->'pins'->1->>'pin'));if b->'access'<>'null'::jsonb then raise exception 'late join bypassed host';end if;
perform public.mg_room_api('move',p||jsonb_build_object('member',b->>'member','team',t2));b:=public.mg_room_api('resume',jsonb_build_object('code',code,'ticket',repeat('b',64)));if b->'access'->>'team'is null then raise exception 'late admission';end if;
-- Separate auto room, including uneven counts and host corrections.
created:=public.ab_api('create',null,'','{"title":"AUTO TEST — rollback"}');g:=(created->>'id')::uuid;h:=created->>'hostToken';p:=jsonb_build_object('kind','ab','game',g,'host',h);
r:=public.mg_room_api('mode',p||'{"mode":"auto"}');code:=r->>'code';
for v in 1..7 loop perform public.mg_room_api('join',jsonb_build_object('code',code,'ticket',lpad(to_hex(v),64,'0'),'name','Auto '||v));end loop;
r:=public.mg_room_api('distribute',p);select array_agg(n)into counts from(select count(*)::int n from public.mg_room_members where room_id=(select id from public.mg_rooms where game_id=g)group by team_id)s;if(select max(x)-min(x)from unnest(counts)x)>1 then raise exception 'uneven distribution';end if;
member:=(r->'members'->0->>'id')::uuid;tid:=(r->'teams'->1->>'id')::uuid;perform public.mg_room_api('move',p||jsonb_build_object('member',member,'team',tid));
perform public.mg_room_api('remove',p||jsonb_build_object('member',r->'members'->6->>'id'));r:=public.mg_room_api('distribute',p);if jsonb_array_length(r->'members')<>6 then raise exception 'waiting removal';end if;
-- ACLs with real auth identifiers, no real accounts or data changed.
insert into auth.users(id,email)values(u1,'portal-owner-'||u1||'@example.test'),(u2,'portal-viewer-'||u2||'@example.test'),(u3,'portal-other-'||u3||'@example.test');
perform set_config('request.jwt.claim.sub',u1::text,true);
r:=public.mg_templates('save',jsonb_build_object('kind','ab','game',g,'token',h,'title','ACL TEST — rollback'));scenario:=(r->>'id')::uuid;
if(select visibility from public.mg_scenario_meta where id=scenario)<>'private'then raise exception 'not private default';end if;
perform set_config('request.jwt.claim.sub',u2::text,true);denied:=false;begin perform public.mg_templates('get',jsonb_build_object('id',scenario));exception when others then denied:=true;end;if not denied then raise exception 'private bypass';end if;
perform set_config('request.jwt.claim.sub',u1::text,true);perform public.mg_scenario_api('invite',jsonb_build_object('id',scenario,'email','portal-viewer-'||u2||'@example.test','permission','view'));
perform set_config('request.jwt.claim.sub',u2::text,true);if public.mg_scenario_level(scenario)<>1 then raise exception 'view level';end if;perform public.mg_scenario_api('get',jsonb_build_object('id',scenario));denied:=false;begin perform public.mg_templates('launch',jsonb_build_object('id',scenario,'request',gen_random_uuid()));exception when others then denied:=true;end;if not denied then raise exception 'view launched';end if;
denied:=false;begin perform public.mg_scenario_api('copy',jsonb_build_object('id',scenario));exception when others then denied:=true;end;if not denied then raise exception 'view copied';end if;
perform set_config('request.jwt.claim.sub',u1::text,true);perform public.mg_scenario_api('invite',jsonb_build_object('id',scenario,'email','portal-viewer-'||u2||'@example.test','permission','launch'));
perform set_config('request.jwt.claim.sub',u2::text,true);r:=public.mg_scenario_api('copy',jsonb_build_object('id',scenario));copied:=(r->>'id')::uuid;if(select owner_id from public.mg_scenario_meta where id=copied)<>u2 then raise exception 'copy ownership';end if;if(select original_author_id from public.mg_scenario_meta where id=copied)<>u1 then raise exception 'copy attribution';end if;
launch:=public.mg_templates('launch',jsonb_build_object('id',scenario,'request',gen_random_uuid()));if launch->>'hostToken'is null then raise exception 'allowed launch failed';end if;
perform set_config('request.jwt.claim.sub',u1::text,true);perform public.mg_scenario_api('invite',jsonb_build_object('id',scenario,'email','portal-viewer-'||u2||'@example.test','permission','edit'));
perform set_config('request.jwt.claim.sub',u2::text,true);perform public.mg_templates('rename',jsonb_build_object('id',scenario,'title','Edited by invited user'));
denied:=false;begin perform public.mg_scenario_api('visibility',jsonb_build_object('id',scenario,'visibility','public'));exception when others then denied:=true;end;if not denied then raise exception 'editor changed access';end if;
perform set_config('request.jwt.claim.sub',u1::text,true);perform public.mg_scenario_api('revoke',jsonb_build_object('id',scenario,'user',u2));
perform set_config('request.jwt.claim.sub',u2::text,true);if public.mg_scenario_access(scenario,'get')then raise exception 'revocation failed';end if;if not public.mg_scenario_access(copied,'edit')then raise exception 'revocation removed independent copy';end if;
perform set_config('request.jwt.claim.sub',u1::text,true);perform public.mg_scenario_api('visibility',jsonb_build_object('id',scenario,'visibility','public'));perform public.mg_scenario_api('metadata',jsonb_build_object('id',scenario,'grade_min',6,'grade_max',7,'topic','Cutting','duration_minutes',75));
perform set_config('request.jwt.claim.sub',u3::text,true);r:=public.mg_scenario_api('search',jsonb_build_object('query','Edited by invited user','grade','6','max_minutes','90','kind','ab'));if jsonb_array_length(r)<>1 then raise exception 'public filters';end if;
perform set_config('request.jwt.claim.sub','',true);if public.mg_scenario_access(scenario,'get')then raise exception 'anonymous scenario access';end if;
if has_function_privilege('anon','public.mg_room_state(uuid,text)','execute')or has_table_privilege('anon','public.mg_room_members','select')or has_table_privilege('authenticated','public.mg_scenario_grants','select')then raise exception 'private table/helper permissions';end if;
end $test$;
select 'PASS: code, PIN, token isolation, reconnect, legacy links, late admission, balanced lobby, removal, private/view/launch/edit/public ACL, revocation, independent copy and filters' tests;
rollback;
