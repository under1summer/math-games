begin;
do $$declare f jsonb;s jsonb;g uuid;h text;t text;v_id uuid:=gen_random_uuid();r jsonb;denied boolean:=false;begin
f:=public.bz_api('create',null,'','{"names":["A","B"],"count":2,"online":false,"economy":{"expected":2,"insight":true,"insight_lead":75}}');g:=(f->>'id')::uuid;h:=f->>'hostToken';s:=public.bz_api('start',g,h,'{"confirmed":true}');t:=s->'links'->0->>'token';assert s->'insight'is distinct from 'null'::jsonb;
perform public.bz_api('paper',g,h,jsonb_build_object('id',gen_random_uuid(),'team',s->'links'->0->>'id','code','1','status','yes'));s:=public.bz_api('paper',g,h,jsonb_build_object('id',gen_random_uuid(),'team',s->'links'->1->>'id','code','1','status','yes'));assert not(s->'insight'->'rare'?'1')and not(s->'insight'->'expensive'?'1');
perform public.bz_api('pause',g,h);perform public.bz_api('finish',g,h);assert(select pauses->0->>'end'is not null and pause_at is null from public.bz_games where id=g);
f:=public.bz_api('create',null,'','{"names":["A","B"],"count":1,"online":false}');g:=(f->>'id')::uuid;h:=f->>'hostToken';s:=public.bz_api('start',g,h,'{"confirmed":true}');perform public.bz_api('paper',g,h,jsonb_build_object('id',v_id,'team',s->'links'->0->>'id','code','1','status','no'));perform public.bz_api('review',g,h,jsonb_build_object('id',v_id,'status','pending'));
update public.bz_games set started_at=now()-interval '76 minutes',ends_at=now()-interval '1 minute'where bz_games.id=g;update public.bz_answers set received_at=now()-interval '2 minutes'where bz_answers.id=v_id;
begin perform public.bz_api('paper',g,h,jsonb_build_object('id',gen_random_uuid(),'team',s->'links'->1->>'id','code','1','status','yes'));exception when others then denied:=true;end;assert denied;assert public.bz_finished(g)is not null;assert not(public.bz_state(g,h)->>'final')::boolean;
s:=public.bz_api('review',g,h,jsonb_build_object('id',v_id,'status','yes'));assert(s->>'final')::boolean;assert s->'teams'->0->>'total'='20';
end $$;
rollback;
select 'PASS: insight excludes closed tasks; finish on pause; natural expiry; review after deadline; finalization' result;
