
(function(g){'use strict';
const pages={od:'optom-dorozhe.html',ab:'abaka.html',ps:'perestrelka.html',birzha:'birzha.html',iv:'invaders.html'},kinds=['od','ab','ps','birzha','iv','p52','xo','maze','bonus','domino','five','soup','spectrum'];
function el(tag,text,attrs={}){const n=document.createElement(tag);if(text!=null)n.textContent=text;for(const[k,v]of Object.entries(attrs)){if(k==='class')n.className=v;else n.setAttribute(k,v)}return n}
function gameURL(a,host=false){const k=a.kind||a.game_kind;if(!kinds.includes(k))throw Error('Неизвестный тип игры');return './'+(pages[k]||'new-games.html?kind='+k)+'#'+new URLSearchParams({game:a.game||a.id||a.game_id,[host?'host':'team']:host?(a.host||a.hostToken||a.host_token):a.team})}
async function room(op,p={}){const d=await BankAuth.rpc('mg_room_api',{op,p});if(d?.error)throw Error(d.error);return d}
function ticket(){return crypto.randomUUID().replaceAll('-','')+crypto.randomUUID().replaceAll('-','')}
g.MathPortal={el,gameURL,room,ticket};
async function entry(){
 const status=document.getElementById('portal-status'),form=document.getElementById('room-form'),code=document.getElementById('room-code'),join=document.getElementById('room-join');
 const tabs=[document.getElementById('player-tab'),document.getElementById('teacher-tab')],panes=[document.getElementById('player-pane'),document.getElementById('teacher-pane')];let timer,activeCode='',generation=0;
 function tab(i){tabs.forEach((t,j)=>{t.setAttribute('aria-selected',String(j===i));t.tabIndex=j===i?0:-1;panes[j].hidden=j!==i});status.textContent=''}
 tabs.forEach((t,i)=>{t.onclick=()=>{tab(i);if(i===1)BankAuth.session().then(auth).catch(e=>status.textContent=e.message)};t.onkeydown=e=>{if(e.key==='ArrowRight'||e.key==='ArrowLeft'){e.preventDefault();const n=1-i;tab(n);tabs[n].focus()}}});
 const hash=new URLSearchParams(location.hash.slice(1));if(hash.has('host'))tab(1);
 function auth(s){document.getElementById('dashboard-link').hidden=!s;if(s&&tabs[1].getAttribute('aria-selected')==='true')location.assign('./dashboard.html')}
 BankAuth.mount(document.getElementById('teacher-auth'),{message:s=>status.textContent=s,onChange:auth});BankAuth.session().then(auth).catch(e=>status.textContent=e.message);
 code.oninput=()=>{code.value=code.value.toUpperCase().replace(/[^A-HJ-NP-Z2-9]/g,'')};
 function key(c){return'mg-room-ticket:'+c}
 function saved(c){try{return localStorage.getItem(key(c))||''}catch(e){return''}}
 function save(c,t){try{localStorage.setItem(key(c),t)}catch(e){status.textContent='Браузер не сохраняет подключение. Скопируйте личную ссылку.'}}
 function wait(d,t,version){
  if(version!==generation)return;
  if(d.removed){clearTimeout(timer);join.replaceChildren(el('p',d.message));form.hidden=false;return}
  if(d.access){clearTimeout(timer);location.assign(gameURL(d.access));return}
  join.replaceChildren(el('h2',d.finished?'Игра завершена':'Вы в комнате'),el('p',d.name+(d.team_name?' · '+d.team_name:'')),el('p',d.finished?'Результаты доступны по вашей игровой ссылке.':'Ожидаем ведущего. Эту страницу можно обновить.'));
  const copy=el('button','Скопировать личную ссылку',{type:'button'});copy.onclick=async()=>{try{const u=new URL('./',location.href);u.hash=new URLSearchParams({room:activeCode,ticket:t});await navigator.clipboard.writeText(u.href);status.textContent='Личная ссылка скопирована. Не передавайте её другим.'}catch(e){status.textContent='Не удалось скопировать. Разрешите доступ к буферу обмена.'}};join.append(copy);
  const again=el('button','Я другой участник',{type:'button'});again.onclick=()=>{if(!confirm('Создать отдельное подключение? Старое место останется в списке ведущего.'))return;clearTimeout(timer);++generation;try{localStorage.removeItem(key(activeCode))}catch(e){}lookup(false)};join.append(again);
  timer=setTimeout(async()=>{try{wait(await room('resume',{code:activeCode,ticket:t}),t,version)}catch(e){if(version===generation){status.textContent=e.message;timer=setTimeout(()=>wait(d,t,version),4000)}}},2500);
 }
 async function lookup(resume=true){
  clearTimeout(timer);const version=++generation;status.textContent='Подключаемся…';activeCode=code.value.trim().toUpperCase();
  try{
   const d=await room('lookup',{code:activeCode});if(version!==generation)return;history.replaceState(null,'','#room='+activeCode);status.textContent='';form.hidden=true;join.replaceChildren(el('h2',d.title||'Математическая игра'));
   const existing=saved(activeCode);if(resume&&existing){try{const state=await room('resume',{code:activeCode,ticket:existing});if(!state.removed){wait(state,existing,version);return}}catch(e){/* A fresh join remains possible when a saved connection expired. */}}
   if(d.finished){join.append(el('p','Игра уже завершена. Используйте сохранённую индивидуальную ссылку.'));return}
   const f=el('form'),label=el('label','Как вас зовут?'),name=el('input',null,{required:'',maxlength:'60',autocomplete:'nickname','aria-label':'Ваше имя'});label.append(name);f.append(label);let team,pin;
   if(d.mode==='ready'){
    const l=el('label','Команда');team=el('select',null,{'aria-label':'Команда',required:''});team.append(el('option','Выберите команду',{value:''}));for(const x of d.teams||[])team.append(el('option',x.name,{value:x.id}));l.append(team);f.append(l);
    const p=el('label','PIN команды');pin=el('input',null,{type:'password',inputmode:'numeric',pattern:'[0-9]{6}',maxlength:'6',required:'',autocomplete:'off','aria-label':'PIN команды'});p.append(pin);f.append(p);
   }else f.append(el('p',d.mode==='auto'?'Ведущий распределит участников по командам.':'Вы подключитесь как самостоятельный игрок.',{class:'portal-note'}));
   const send=el('button','Войти в комнату',{type:'submit',class:'primary'});f.append(send);join.append(f);name.focus();
   f.onsubmit=async e=>{e.preventDefault();if(!f.reportValidity())return;send.disabled=true;status.textContent='';const t=ticket();try{const state=await room('join',{code:activeCode,name:name.value,ticket:t,team:team?.value,pin:pin?.value});save(activeCode,t);wait(state,t,version)}catch(e){status.textContent=e.message;send.disabled=false}};
   const back=el('button','Другой код',{type:'button'});back.onclick=()=>{++generation;join.replaceChildren();form.hidden=false;code.focus()};join.append(back);
  }catch(e){status.textContent=e.message;form.hidden=false}
 }
 form.onsubmit=e=>{e.preventDefault();if(form.reportValidity())lookup()};
 const initial=hash.get('room');if(initial){code.value=initial.toUpperCase().slice(0,6);const recovery=hash.get('ticket');if(recovery&&/^[0-9a-f]{64}$/.test(recovery)){save(code.value,recovery);history.replaceState(null,'','#room='+code.value)}if(form.reportValidity())lookup()}
}
async function dashboard(){
 const status=document.getElementById('portal-status'),workspace=document.getElementById('teacher-workspace'),recent=document.getElementById('recent-rooms');
 async function draw(s){workspace.hidden=!s;if(!s)return;try{const rows=await room('recent');recent.replaceChildren(...rows.map(r=>{const a=el('a',r.code+' · '+new Date(r.created_at).toLocaleDateString('ru-RU'));a.href=gameURL(r,true);const p=el('p');p.append(a);return p}));if(!rows.length)recent.append(el('p','Создайте игру из каталога или запустите сохранённый сценарий.'))}catch(e){status.textContent=e.message}}
 BankAuth.mount(document.getElementById('dashboard-auth'),{message:s=>status.textContent=s,onChange:draw});BankAuth.session().then(draw).catch(e=>status.textContent=e.message);
 document.getElementById('profile-name').onclick=async()=>{try{const p=await BankAuth.rpc('mg_scenario_api',{op:'profile',p:{}},true),name=prompt('Имя автора в библиотеке',p.name);if(name===null)return;await BankAuth.rpc('mg_scenario_api',{op:'profile',p:{name}},true);status.textContent='Имя автора сохранено.'}catch(e){status.textContent=e.message}};
}
function start(){if(document.body.dataset.portal==='entry')entry();if(document.body.dataset.portal==='dashboard')dashboard()}
if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',start,{once:true});else start();
})(window);
