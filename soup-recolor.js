// Extra controls for Primordial Soup. All decisions and deadlines are enforced on the server.
(function(g){
'use strict';
const el=(tag,text,cls)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;if(cls)n.className=cls;return n};
const byId=id=>document.getElementById(id);
let signature,latest,probeAfter=0,enabled=false;
async function api(args){
 if(enabled || (args.op==='state' && Date.now()>=probeAfter)){
  try{
   const state=await BankAuth.rpc('tg_soup_api',args);
   enabled=true;
   return state;
  }catch(err){
   // Never repeat a write after an uncertain response.
   if(args.op!=='state'||enabled)throw err;
   probeAfter=Date.now()+60000;
  }
 }
 if(args.op.endsWith('_color'))throw Error('Обновите страницу игры');
 return BankAuth.rpc('ng_api',args);
}
function swatch(color){
 const chip=el('span',null,'soup-chip'),dot=el('i');
 dot.style.background=TourGames.soup.colors[color-1];
 chip.append(dot,TourGames.soup.names[color-1]);
 return chip;
}
const coord=n=>TourGames.soup.coord(n);
function button(text,action){
 const b=el('button',text);b.type='button';b.onclick=action;return b;
}
function dialog(title,subtitle,content,submit,action){
 return new Promise(resolve=>{
  const d=el('dialog',null,'soup-dialog'),error=el('p',null,'soup-error'),row=el('div',null,'soup-actions');
  d.setAttribute('aria-label',title);error.setAttribute('role','alert');
  const cancel=button('Вернуться',()=>d.close()),ok=button(submit,async()=>{
   ok.disabled=cancel.disabled=true;
   try{await action();d.close('ok')}
   catch(e){error.textContent=e.message}
   finally{ok.disabled=cancel.disabled=false}
  });
  cancel.autofocus=true;ok.className='soup-submit';
  d.oncancel=e=>{if(cancel.disabled)e.preventDefault()};
  d.onclose=()=>{d.remove();resolve(d.returnValue==='ok')};
  row.append(cancel,ok);d.append(el('h3',title),el('p',subtitle),content,error,row);
  document.body.append(d);d.showModal();
 });
}
function confirmSend(code,pick){
 const info=el('div',null,'soup-preview');
 info.append(el('strong','Клетка '+coord(pick.cell)),swatch(pick.color));
 return dialog('Сдать задачу №'+code+'?','Проверьте клетку и цвет. Попытка только одна.',info,'Подтвердить и отправить',()=>{});
}
async function change(r,op,color){
 const current=latest.S.records.find(x=>x.id===r.id);
 if(current?.status!=='yes'||current.paint?.color!==r.paint.color)throw Error('Состояние клетки изменилось. Откройте её заново.');
 const result=await latest.mutate(op,{id:r.id,from:r.paint.color,color});
 if(!result)throw Error('Дождитесь завершения предыдущего действия.');
}
function choose(r){
 const host=latest.host,p=r.paint,list=el('div',null,'soup-options'),team=latest.S.teams.find(t=>t.id===r.team_id);
 let color;
 for(let i=1;i<=4;i++){
  if(i===p.color)continue;
  const b=button('',()=>{color=i;for(const child of list.children)child.setAttribute('aria-pressed',String(child===b))});
  b.setAttribute('aria-pressed','false');b.append(swatch(i));list.append(b);
 }
 const box=el('div');box.append(swatch(p.color),el('p',host?'Выберите новый цвет.':'Выберите новый цвет. Запрос можно отправить один раз. До решения ведущего поле не изменится.'),list);
 return dialog(team.name+' · №'+r.code,'Клетка '+coord(p.cell),box,host?'Перекрасить':'Отправить запрос ведущему',async()=>{
  if(!color)throw Error('Выберите новый цвет');
  await change(r,host?'set_color':'request_color',color);
 });
}
const words={request_color:'Запрос',approve_color:'Одобрено',reject_color:'Отклонено',set_color:'Ведущий изменил цвет',void:'Запрос отменён'};
function history(records,host,names){
 const items=[];
 for(const r of records)for(const e of r.paint?.events||[])items.push({r,e});
 if(!items.length)return null;
 const d=el('details');d.id='soup-log';d.open=!!byId(d.id)?.open;d.append(el('summary','История цветов'));
 for(const {r,e} of items.sort((a,b)=>Date.parse(b.e.at)-Date.parse(a.e.at))){
  const line=el('p',new Date(e.at).toLocaleTimeString('ru-RU')+' · '+(host?names.get(r.team_id)+' · ':'')+'№'+r.code+' · '+coord(r.paint.cell)+' · '+words[e.action]+' ');
  if(e.from)line.append(swatch(e.from),' → ',swatch(e.to));
  d.append(line);
 }
 return d;
}
function timer(now){
 for(const b of document.querySelectorAll('[data-soup-until]')){
  const sec=Math.max(0,Math.ceil((+b.dataset.soupUntil-now)/1000));
  b.hidden=!sec;
  if(sec)b.textContent='Изменить цвет · '+Math.floor(sec/60)+':'+String(sec%60).padStart(2,'0');
  else {b.parentElement.remove();const p=byId('soup-changes');if(p&&!p.querySelector('.soup-line'))p.querySelector('h3')?.remove()}
 }
}
function render(ctx){
 latest=ctx;
 const {S,host}=ctx;
 if(!S.soupColors||(!host&&!S.me))return;
 const sig=JSON.stringify([ctx.running(),S.records,S.teams.map(t=>t.name)]);
 if(sig===signature&&byId("soup-changes")){timer(Date.now()+ctx.offset);return}
 signature=sig;
 const names=new Map(S.teams.map(t=>[t.id,t.name])),panel=el('section',null,'soup-changes');
 panel.id='soup-changes';
 const now=Date.now()+ctx.offset;
 for(const r of S.records.slice().reverse()){
  const p=r.paint;
  if(!p?.cell||r.status!=='yes')continue;
  const until=Math.min(Date.parse(r.received_at)+180000,Date.parse(S.end));
  const waiting=p.outcome==='waiting';
  if(!waiting&&(host||p.used||!S.online||!ctx.running()||until<=now))continue;
  const line=el('div',null,'soup-line');
  line.append(el('strong',(host?names.get(r.team_id)+' · ':'')+'№'+r.code+' · '+coord(p.cell)),swatch(p.color));
  if(waiting){
   line.append('→',swatch(p.requested));
   if(host){
    for(const [title,op] of [['Разрешить','approve_color'],['Отклонить','reject_color']]){
     line.append(button(title,async()=>{try{await change(r,op)}catch(e){ctx.message(e.message)}}));
    }
   }else line.append(el('small','У ведущего'));
  }else{
   const b=button('Изменить цвет',()=>choose(r));b.dataset.soupUntil=until;line.append(b);
  }
  panel.append(line);
 }
 if(panel.childElementCount)panel.prepend(el('h3',host?'Запросы на перекрашивание':'Цвет сданных задач'));
 const log=history(S.records,host,names);
 if(log)panel.append(log);
 const old=byId(panel.id);
 if(old)old.replaceWith(panel);
 else if(host)byId('host').after(panel);
 else byId('composer').after(panel);
 timer(now);
}
function hostCell(b,team,ctx,cell){
 if(!ctx.host||!ctx.S.soupColors)return;
 const r=ctx.S.records.find(x=>x.team_id===team.id&&x.status==='yes'&&x.paint?.cell===cell);
 if(!r)return;
 b.disabled=false;b.title+=' · №'+r.code+' · Изменить цвет';b.setAttribute('aria-label',b.title);
 b.onclick=()=>choose(r);
}
g.SoupChanges={api,confirmSend,render,hostCell,timer};
})(window);
