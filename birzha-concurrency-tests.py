"""Live smoke test: only creates clearly named QA sessions, then finishes them for normal retention."""
import concurrent.futures, json, subprocess, uuid
BASE='https://qavxgdmiqtguplnamybd.supabase.co/rest/v1/rpc/'
KEY='sb_publishable_xJGfu2sgjl9Ix6rGkiTtgA_vu5wrwzO'
def rpc(name,p):
 raw=subprocess.check_output(['curl','-fsS',BASE+name,'-H','apikey: '+KEY,'-H','Content-Type: application/json','--data-binary',json.dumps(p)],stderr=subprocess.PIPE)
 return json.loads(raw)
f=rpc('bz_api',{'op':'create','payload':{'title':'QA Birzha concurrent requests','names':['QA A','QA B','QA C','QA D'],'count':2,'economy':{'expected':2,'investments':True,'markers':1}}})
g=f['id'];h=f['hostToken']
def api(op,p=None,t=h):return rpc('bz_api',{'op':op,'game':g,'token':t,'payload':p or {}})
try:
 s=api('state');teams=s['links'];rows=rpc('mg_tasks',{'k':'birzha','g':g,'t':h,'op':'get'})['rows']
 for r in rows:r['content']={'condition':'QA: 1','mode':'number','key':'1','kind':'standard','module_config':{}}
 rpc('mg_tasks',{'k':'birzha','g':g,'t':h,'op':'save','payload':{'rows':rows}});api('start',{'confirmed':True})
 requests=[]
 for team in teams:
  p={'id':str(uuid.uuid4()),'code':'1','answer':'1'}
  requests.extend([(p,team['token']),(p,team['token'])])
 with concurrent.futures.ThreadPoolExecutor(8)as pool:responses=list(pool.map(lambda a:api('submit',a[0],a[1]),requests))
 s=api('state');assert len(s['records'])==4;assert sorted(t['total']for t in s['teams'])==[14,16,18,20];assert s['market'][0]['closed']
 wins=sorted(s['records'],key=lambda r:(r['received_at'],r['seq']))
 for ordinal,r in enumerate(wins):
  award=next(x for x in s['ledger']if x['answer_id']==r['id']);assert award['base']==[20,18,16,14][ordinal]
 # Double-click/retry consumes precisely one marker; no foreign investment is returned.
 p={'id':str(uuid.uuid4()),'code':'2'}
 with concurrent.futures.ThreadPoolExecutor(4)as pool:list(pool.map(lambda _:api('invest',p,teams[0]['token']),range(4)))
 s=api('state');assert len(s['investments'])==1;assert api('state',t=teams[1]['token'])['investments']==[]
 assert all('key'not in t['content']for t in api('state',t=teams[0]['token'])['tasks'])
 print('PASS: concurrent submissions; idempotent retries; four distinct prices; receipt ordering; single marker; privacy')
finally:api('finish')
