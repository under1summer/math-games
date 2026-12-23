-- Disposable test: no real answers are edited.
begin;
do $$
declare
 f jsonb; g uuid; h text; t text; other_t text; tid uuid; s jsonb; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); x jsonb; v int;
begin
 f:=public.ng_api('create',null,'','{"kind":"soup","online":false,"names":["QA A","QA B"]}');
 g:=(f->>'id')::uuid; h:=f->>'hostToken';
 s:=public.tg_soup_api('start',g,h,'{}');
 t:=s#>>'{links,0,token}'; other_t:=s#>>'{links,1,token}'; tid:=(s#>>'{links,0,id}')::uuid;
 perform public.tg_soup_api('submit',g,h,jsonb_build_object('id',a,'team',tid,'code','1','answer','QA','verdict','yes','cell',2,'color',1));
 perform public.tg_soup_api('submit',g,h,jsonb_build_object('id',b,'team',tid,'code','2','answer','QA','verdict','no','cell',3,'color',1));
 update public.ng_games set online=true where id=g;
 x:=jsonb_build_object('id',a,'color',3,'from',1);
 begin perform public.tg_soup_api('request_color',g,other_t,x); raise exception 'foreign team' using errcode='ZX001'; exception when sqlstate 'P0001' then null; end;
 begin perform public.tg_soup_api('request_color',g,t,x||jsonb_build_object('id',b)); raise exception 'black' using errcode='ZX001'; exception when sqlstate 'P0001' then null; end;
 s:=public.tg_soup_api('request_color',g,t,x);
 assert s#>>'{records,0,paint,outcome}'='waiting' and s#>>'{teams,0,field,1}'='1';
 begin perform public.tg_soup_api('approve_color',g,t,x); raise exception 'self approval' using errcode='ZX001'; exception when sqlstate 'P0001' then null; end;
 begin perform public.tg_soup_api('request_color',g,t,x); raise exception 'duplicate' using errcode='ZX001'; exception when sqlstate 'P0001' then null; end;
 update public.ng_submissions set received_at=clock_timestamp()-interval '4 minutes' where id=a;
 s:=public.tg_soup_api('approve_color',g,h,x);
 assert s#>>'{teams,0,field,1}'='3' and s#>>'{records,0,paint,outcome}'='approved';
 assert (s#>>'{teams,0,total}')::int=(public.tg_soup_score(s#>'{teams,0,field}')->>'total')::int;
 s:=public.tg_soup_api('set_color',g,h,jsonb_build_object('id',a,'color',2,'from',3));
 assert s#>>'{teams,0,field,1}'='2' and jsonb_array_length(s#>'{records,0,paint,events}')=3;
 update public.ng_submissions set status='yes',received_at=clock_timestamp()-interval '3 minutes' where id=b;
 x:=x||jsonb_build_object('id',b);
 begin perform public.tg_soup_api('request_color',g,t,x); raise exception 'late' using errcode='ZX001'; exception when sqlstate 'P0001' then null; end;
 update public.ng_submissions set received_at=clock_timestamp() where id=b;
 perform public.tg_soup_api('request_color',g,t,x);
 s:=public.tg_soup_api('reject_color',g,h,x);
 assert s#>>'{teams,0,field,2}'='1' and s#>>'{records,1,paint,outcome}'='rejected';
 assert public.tg_soup_api('state',g,other_t,'{}')->'records'='[]'::jsonb;
end $$;
rollback;
