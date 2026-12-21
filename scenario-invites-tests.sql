-- Isolated regression. Both accounts, scenarios, links and runs roll back.
begin;
do $test$
declare
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); src uuid; ticket uuid; dst uuid;
 k text; obj jsonb; clone jsonb; r jsonb; denied boolean; fn text;
begin
 if has_function_privilege('anon','public.mg_invite(text,uuid)','execute')
 or has_table_privilege('authenticated','public.mg_invites','select') then raise exception 'Unexpected access'; end if;
 insert into auth.users(id,email) values(a,a||'@example.invalid'),(b,b||'@example.invalid');
 foreach k in array array['soup','xo','spectrum','ab'] loop
  perform set_config('request.jwt.claim.sub',a::text,true);
  if k='ab' then
   fn:='mg_templates';
   r:=public.ab_api('create',null,'','{"title":"Original private title"}');
   perform public.ab_api('configure',(r->>'id')::uuid,r->>'hostToken','{"themes":2,"tasks":2,"minutes":75,"names":["Private A","Private B"]}');
  else
   fn:='ng_templates';
   r:=public.ng_api('create',null,'',jsonb_build_object('kind',k,'minutes',75,'names',jsonb_build_array('Private A','Private B')));
  end if;
  execute format('select public.%I($1,$2)',fn) into obj using 'save'::text,
   jsonb_build_object('game',r->>'id','token',r->>'hostToken','title','Example','kind',k);
  src:=(obj->>'id')::uuid;
  ticket:=(public.mg_invite('enable',src)->>'code')::uuid;
  if ticket is null or (public.mg_invite('enable',src)->>'code')::uuid<>ticket then raise exception 'Unstable link';end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  denied:=false;
  begin perform public.mg_invite('disable',src);exception when raise_exception then denied:=true;end;
  if not denied then raise exception 'Foreign access';end if;
  if public.mg_invite('preview',ticket)->>'title' is distinct from 'Example' then raise exception 'Preview';end if;
  dst:=(public.mg_invite('copy',ticket)->>'id')::uuid;
  if dst is null or src=dst or (public.mg_invite('copy',ticket)->>'id')::uuid<>dst then raise exception 'Duplicate';end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform public.mg_invite('disable',src);
  perform set_config('request.jwt.claim.sub',b::text,true);
  denied:=false;
  begin perform public.mg_invite('preview',ticket);exception when raise_exception then denied:=true;end;
  if not denied then raise exception 'Revocation';end if;
  execute format('select public.%I($1,$2)',fn) into clone using 'get'::text,jsonb_build_object('id',dst);
  if clone::text like '%Private%' or clone#>>'{settings,names,0}' is distinct from 'Команда 1'
  or clone#>>'{settings,minutes}' is distinct from '75' then raise exception 'Incorrect settings';end if;
  execute format('select public.%I($1,$2)',fn) into obj using 'launch'::text,jsonb_build_object('id',dst,'request',gen_random_uuid());
  if obj->>'id' is null or obj->>'id'=r->>'id' or obj->>'hostToken'=r->>'hostToken' then raise exception 'Invalid run';end if;
 end loop;
end $test$;
rollback;
select 'invite_tests_passed' as result;
