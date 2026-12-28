
(function(g){'use strict';
const {el,room}=g.MathPortal;const path=location.pathname,query=new URLSearchParams(location.search),kind=query.get('kind')||(/abaka/.test(path)?'ab':/optom/.test(path)?'od':/perestrelka/.test(path)?'ps':/invaders/.test(path)?'iv':/birzha/.test(path)?'birzha':null);
const modes=[['ready','Готовые команды · PIN'],['individual','Индивидуальный'],['auto','Автоматическое распределение']];
function modeSelect(){const s=el('select',null,{'aria-label':'Подключение участников'});for(const[v,t]of modes)s.append(el('option',t,{value:v}));return s}
function creation(){
 const form=document.querySelector('#create-form,#iv-create-form'),button=document.querySelector('button#create,button#createGame');
 if(!form&&!button)return;const box=el('div',null,{class:'room-create'}),label=el('label','Подключение участников '),select=modeSelect();label.append(select);box.append(label);
 if(form)form.prepend(box);else button.before(box);
 const save=()=>{try{sessionStorage.setItem('mg-room-create:'+path+'?'+(kind||''),select.value)}catch(e){}};
 if(form)form.addEventListener('submit',save,{capture:true});else button.addEventListener('click',save,{capture:true});
}
async function host(route){
 const game=route.get('game'),token=route.get('host'),base={kind,game,host:token},panel=el('section',null,{class:'room-panel','aria-label':'Подключение участников'}),bar=el('div',null,{class:'room-bar'}),code=el('strong','…',{class:'room-code'}),copy=el('button','Ссылка',{type:'button',title:'Скопировать общую ссылку подключения'}),qrDetails=el('details'),qrSummary=el('summary','QR-код'),qr=el('img',null,{class:'room-qr',alt:'QR-код подключения к комнате'}),details=el('details'),summary=el('summary','Участники и подключение'),body=el('div'),status=el('p',null,{role:'status',class:'portal-status'});
 qrDetails.append(qrSummary,qr);bar.append(el('span','Комната'),code,copy,qrDetails);details.append(summary,body);panel.append(bar,details,status);try{if(sessionStorage.getItem('mg-scenario-edit:'+game))panel.append(el('p','Измените задачи и настройки, затем нажмите «Сохранить сценарий» → «Обновить исходный сценарий».',{class:'portal-note'}))}catch(e){}
 const main=document.querySelector('main');if(!main)return;const h=main.querySelector(':scope>header');if(h)h.after(panel);else main.prepend(panel);
 let current,last='',timer,busy=false,pins=[],pending=true,disposed=false;
 const call=async(op,p={})=>{status.textContent='';return room(op,{...base,...p})};
 async function action(op,p={},question){if(busy)return;if(question&&!confirm(question))return;busy=true;try{render(await call(op,p),true);status.textContent='Сохранено.'}catch(e){status.textContent=e.message}finally{busy=false}}
 copy.onclick=async()=>{try{const u=new URL('./',location.href);u.hash='room='+current.code;await navigator.clipboard.writeText(u.href);status.textContent='Ссылка подключения скопирована.'}catch(e){status.textContent='Не удалось скопировать ссылку.'}};
 function render(d,force=false){
  current=d;code.textContent=d.code;summary.textContent='Участники и подключение · '+d.members.length;
  if(!qr.src&&g.qrcode){const u=new URL('./',location.href);u.hash='room='+d.code;const q=g.qrcode(0,'M');q.addData(u.href);q.make();qr.src=q.createDataURL(4,4)}
  if(d.pins?.length)pins=d.pins;
  const sig=JSON.stringify({...d,pins:[]});if(sig===last)return;if(!force&&body.contains(document.activeElement)&&/^(INPUT|SELECT|TEXTAREA)$/.test(document.activeElement.tagName))return;last=sig;body.replaceChildren();
  const frozen=d.started||d.released,settings=el('div',null,{class:'room-settings'}),ml=el('label','Режим подключения'),ms=modeSelect();ms.value=d.mode;ms.disabled=frozen||d.members.length>0;ms.onchange=()=>action('mode',{mode:ms.value});ml.append(ms);
  const nl=el('label',d.mode==='individual'?'Места игроков':'Команды'),count=el('input',null,{type:'number',min:'1',max:'32',value:d.teams.length,'aria-label':'Количество команд или игроков'}),apply=el('button','Применить число',{type:'button'});count.disabled=apply.disabled=frozen;nl.append(count);apply.onclick=()=>action('roster',{count:Number(count.value)},'Применить число команд? Участники вернутся в ожидание распределения, PIN-коды будут сброшены. Сначала сохраните остальные настройки игры.');settings.append(ml,nl,apply);body.append(settings);
  const note=el('p',d.mode==='individual'?'До старта места добавляются автоматически в пределах правил игры. Оставьте свободные места для опоздавших: после старта состав игровых команд фиксируется.':d.mode==='auto'?'Распределите участников и откройте подключение. До этого игровые ссылки скрыты.':'Каждая команда получает свой PIN. Участники команды видят общий игровой прогресс.',{class:'portal-note'});body.append(note);
  const buttons=el('div',null,{class:'portal-actions'});
  if(d.mode==='ready'){const p=el('button','Выдать новые PIN',{type:'button'});p.onclick=()=>action('pins',{},'Выдать новые PIN для всех команд? Старые PIN перестанут работать. Скопируйте новые: они показываются только сейчас.');buttons.append(p)}
  if(d.mode==='auto'){const distribute=el('button',d.members.some(m=>m.team)?'Распределить заново':'Распределить случайно',{type:'button'});distribute.disabled=frozen;distribute.onclick=()=>action('distribute',{},'Распределить участников равномерно по командам? Текущее распределение изменится.');buttons.append(distribute)}
  const open=el('button',frozen?'Подключение открыто':'Открыть подключение к игре',{type:'button',class:'primary'});open.disabled=frozen;open.onclick=()=>action('open',{},'Открыть участникам игровые страницы? После этого их команды будут зафиксированы. Саму игру запускайте штатной кнопкой «Начать игру».');buttons.append(open);body.append(buttons);
  if(pins.length&&d.mode==='ready'){const pb=el('div',null,{class:'room-pins'});for(const p of pins){const item=el('span',p.name+' · ');item.append(el('code',p.pin));pb.append(item)}body.append(pb)}
  const teams=el('details');teams.append(el('summary','Названия команд'));for(const t of d.teams){const row=el('div',null,{class:'portal-actions'}),input=el('input',null,{value:t.name,maxlength:'60','aria-label':'Название команды'}),save=el('button','Сохранить',{type:'button'});input.disabled=save.disabled=d.started;save.onclick=()=>action('rename',{team:t.id,name:input.value});row.append(input,save);teams.append(row)}body.append(teams);
  const scroll=el('div',null,{class:'room-scroll'}),table=el('table'),thead=el('thead'),tr=el('tr');for(const t of ['Участник','Команда','Допуск',''])tr.append(el('th',t,{scope:'col'}));thead.append(tr);table.append(thead);const tbody=el('tbody');
  for(const m of d.members){
   const r=el('tr'),name=el('td',m.name,{class:'room-member-name'}),cell=el('td'),select=el('select',null,{'aria-label':'Команда: '+m.name}),empty=el('option','В ожидании',{value:''});select.append(empty);for(const t of d.teams)select.append(el('option',t.name,{value:t.id}));select.value=m.team||'';select.disabled=frozen&&m.admitted;select.onchange=()=>{if(select.value)action('move',{member:m.id,team:select.value})};cell.append(select);const state=el('td',m.admitted?'Допущен':'Ожидает'),actions=el('td'),remove=el('button','Убрать',{type:'button'});remove.disabled=frozen&&m.admitted;remove.onclick=()=>action('remove',{member:m.id},'Убрать '+m.name+' из комнаты ожидания?');
   if(!m.admitted&&m.team){const admit=el('button','Допустить',{type:'button'});admit.onclick=()=>action('move',{member:m.id,team:m.team});actions.append(admit)}actions.append(remove);r.append(name,cell,state,actions);tbody.append(r);
  }
  table.append(tbody);scroll.append(table);body.append(scroll);if(!d.members.length)body.append(el('p','Участники появятся здесь после ввода кода комнаты.',{class:'portal-note'}));
 }
 async function refresh(){if(disposed)return;try{let d=await call('host');if(pending){pending=false;let mode;try{const key='mg-room-create:'+path+'?'+kind;mode=sessionStorage.getItem(key);sessionStorage.removeItem(key)}catch(e){}if(mode&&!d.started&&!d.released&&!d.members.length)d=await call('mode',{mode})}if(!busy)render(d)}catch(e){status.textContent=e.message}finally{if(!disposed)timer=setTimeout(refresh,3500)}}
 g.addEventListener('pagehide',()=>{disposed=true;clearTimeout(timer)},{once:true});BankAuth.onChange(()=>{last=''});refresh();
}
function start(){if(!kind)return;const route=new URLSearchParams(location.hash.slice(1));if(route.has('game')&&route.has('host'))host(route);else if(!route.has('game'))creation()}
if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',start,{once:true});else start();
})(window);
