/* Private scenarios: fresh games, immutable task snapshots, recoverable launches. */
(function(g){'use strict';
const names={five:'Пять на пять',soup:'Первичный бульон',spectrum:'Спектр',iv:'Захватчики',od:'Оптом дороже',ab:'Математическая абака',ps:'Перестрелка',birzha:'Математическая биржа',p52:'Плюс 5 — минус 2',xo:'Математические крестики-нолики',maze:'Лабиринт',bonus:'Бонусы',domino:'Математическое домино'},pages={iv:'invaders.html',od:'optom-dorozhe.html',ab:'abaka.html',ps:'perestrelka.html',birzha:'birzha.html'};
const ngKinds=new Set(['p52','xo','maze','bonus','domino','iv','five','soup','spectrum']),ngTemplates=new Set();
const el=(tag,text)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;return n},rpc=async(op,payload={})=>{if(op==='list'||op==='recent'){const data=await Promise.all([BankAuth.rpc('mg_templates',{op,payload},true),BankAuth.rpc('ng_templates',{op,payload},true).catch(e=>{if(/function.*ng_templates|Could not find/.test(e.message))return[];throw e})]);if(op==='list')data[1].forEach(t=>ngTemplates.add(t.id));return data.flat().sort((a,b)=>String(b.updated_at||b.created_at).localeCompare(String(a.updated_at||a.created_at)))}const isNg=ngKinds.has(payload.kind)||ngTemplates.has(payload.id);const r=await BankAuth.rpc(isNg?'ng_templates':'mg_templates',{op,payload},true);if(isNg&&r.id)ngTemplates.add(r.id);return r},key=(k,id)=>'mg-scenario:'+k+':'+id;
function url(r){return './'+(pages[r.kind||r.game_kind]||'new-games.html?kind='+(r.kind||r.game_kind))+'#'+new URLSearchParams({game:r.id||r.game_id,host:r.hostToken||r.host_token})}
function remember(r){try{localStorage.setItem(key(r.kind,r.id),r.template_id)}catch(e){}}
function mount(parent,{kind,id,token,beforeSave}){const b=el('button','Сохранить сценарий');b.type='button';parent.append(b);b.onclick=()=>{let original;try{original=localStorage.getItem(key(kind,id))}catch(e){}const actions=[{label:'Сохранить новый сценарий',run:v=>save(v,false)}];if(original)actions.push({label:'Обновить исходный сценарий',run:v=>save(v,true)});let authMount;const dialog=ReviewGrid.open({onClose:()=>authMount?.destroy(),title:'Сохранить игру для повторного использования',emptyMessage:'Сохранятся задачи и применённые настройки, без персональных данных участников. Параметры поля, команд и режима сдачи сначала сохраните штатной кнопкой игры. Ответы, баллы и ссылки команд не входят в сценарий. Каждый запуск создаёт новую игру. Сценарий хранится до ручного удаления.',fields:[{name:'title',label:'Название сценария',value:names[kind]}],actions});const auth=el('div');dialog.insertBefore(auth,dialog.querySelector('.grid-review-actions'));authMount=BankAuth.mount(auth,{message:s=>dialog.querySelector('.review-error').textContent=s});async function save(v,update){if(!v.title||v.title.length>100)throw Error('Название: от 1 до 100 символов');await BankAuth.required();await beforeSave?.();const r=await rpc('save',{id:update?original:null,kind,game:id,token,title:v.title});try{localStorage.setItem(key(kind,id),r.id)}catch(e){}ReviewGrid.open({title:r.task_status&&r.task_status.ready<r.task_status.total?'Сценарий сохранён как черновик':'Сценарий сохранён',emptyMessage:(r.task_status?summary(r.task_status)+'\n':'')+'Откройте «Мои сценарии» в кабинете ведущего. Пустые позиции нужно заполнить перед стартом игры.'})}}}
function taskStatus(tasks){const missing=[];let filled=0,ready=0;for(const row of tasks){const c=row.content||{},hasText=!!c.condition?.trim()||!!(c.images||c.module_config?._images)?.length,hasKey=c.kind==='cutting'||c.mode==='manual'||!!c.key?.trim();if(hasText)filled++;if(hasText&&hasKey)ready++;else missing.push({code:row.code,reason:hasText?'Нет ключа проверки':'Нет условия'})}return{total:tasks.length,filled,ready,missing}}
function summary(s){return 'Заполнено '+s.filled+' из '+s.total+' · готово к игре '+s.ready+' из '+s.total}
async function preview(id){const t=await rpc('get',{id}),s=t.task_status||taskStatus(t.tasks),dialog=ReviewGrid.open({title:t.title+' · задачи сценария',emptyMessage:summary(s)+(s.ready<s.total?'\nЭто черновик. Перед стартом заполните недостающие позиции и сохраните задачи игры.':'\nВсе позиции заполнены.'),meta:'Здесь показана сохранённая версия. Для изменения создайте игру по сценарию, заполните задачи и выберите «Обновить исходный сценарий».'});const list=el('div');for(const row of t.tasks){const c=row.content||{},details=el('details'),missing=s.missing.find(x=>x.code===row.code);details.append(el('summary',row.code+' · '+(c.title||c.condition?.slice(0,65)||'Пустая позиция')+(missing?' · '+missing.reason:'')));if(c.condition?.trim()||(c.images||c.module_config?._images)?.length){const view=el('div');TaskManager.render(view,c,{readonly:true});details.append(view);if(c.kind!=='cutting'){const answer=el('details');answer.append(el('summary','Проверка и ответ · только владельцу'),el('p',c.mode==='manual'?'Ручная проверка':c.key||'Ключ не задан'));details.append(answer)}}else details.append(el('p','Условие не заполнено. Интерактивная фигура также не создаётся автоматически.'));list.append(details)}dialog.insertBefore(list,dialog.querySelector('.grid-review-actions'))}
// Run-specific options never modify the template. Keep native launches when unchanged.
function duration(card,t){
 const k=t.game_kind,step=k==='ps'?Number(t.settings.rounds):1;
 const initial=k==='ps'?step*Number(t.settings.interval):Number(t.settings.minutes);
 const max=k==='ps'?step*120:k==='ab'?300:1440;
 if(k==='bonus'||(!ngKinds.has(k)&&k!=='ab'&&k!=='ps')||!Number.isInteger(initial)||initial<1)return null;
 const label=el('label','Длительность игры, мин '),input=el('input');
 input.type='number';input.min=step;input.max=max;input.step=step;input.required=true;
 input.value=initial;input.style.width='6em';
 label.style.display='inline-block';label.style.margin='0 16px 10px 0';
 label.append(input);card.append(label);
 if(k==='ps'){
  const hint=el('span');card.append(hint);
  input.oninput=()=>{const m=Number(input.value);hint.textContent=m>=step&&m<=max&&m%step===0?step+' × '+m/step+' мин':'Шаг в минутах — '+step;};
  input.oninput();
 }
 return ()=>{
  const value=Number(input.value);
  if(!Number.isInteger(value)||value<step||value>max||value%step!==0){
   input.focus();if(k==='ps')throw Error('Укажите от '+step+' до '+max+' минут с шагом '+step+'.');throw Error('Укажите длительность игры в целых минутах от 1 до '+max+'.');
  }
  return value===initial?null:value;
 };
}
function roster(card,t){
 if(!['soup','spectrum','xo'].includes(t.game_kind))return null;
 const initial=t.settings.names, label=el('label','Команд при запуске '),count=el('input'),details=el('details'),fields=el('div');
 count.type='number';count.min=1;count.max=32;count.value=initial.length;count.style.width='6em';
 label.append(count);details.append(el('summary','Названия команд'),fields);card.append(label,details);
 const inputs=[];
 function resize(){
  const n=Number(count.value);
  if(!Number.isInteger(n)||n<1||n>32)return;
  while(inputs.length<n){
   const i=inputs.length,b=el('input');b.value=initial[i]||'Команда '+(i+1);b.maxLength=60;
   b.setAttribute('aria-label','Название команды '+(i+1));b.style.width='95%';fields.append(b);inputs.push(b);
  }
  inputs.forEach((b,i)=>b.hidden=i>=n);
 }
 count.oninput=resize;resize();
 return ()=>{
  resize();const n=Number(count.value);
  if(!Number.isInteger(n)||n<1||n>32)throw Error('Укажите от 1 до 32 команд.');
  const values=inputs.slice(0,n).map(i=>i.value.trim());
  if(values.some(x=>!x||x.length>60)||new Set(values).size!==n){details.open=true;throw Error('Укажите разные непустые названия команд до 60 символов.')}
  return JSON.stringify(values)===JSON.stringify(initial)?null:values;
 };
}
function localRuns(uid){
 const storage='mg-roster-runs:'+uid;
 let data=[];
 try{data=JSON.parse(localStorage.getItem(storage)||'[]')}catch(e){}
 return {data,save(r){localStorage.setItem(storage,JSON.stringify([r,...data.filter(x=>x.game_id!==r.game_id)].slice(0,20)))}};
}
async function launchRoster(t,values,uid,minutes){
 const store=localRuns(uid),prior=store.data.find(x=>x.pending&&x.template_id===t.id);
 if(!prior)localStorage.setItem('mg-roster-runs:'+uid,JSON.stringify(store.data));
 const data=await rpc('get',{id:t.id});
 if(data.game_kind!==t.game_kind||!Array.isArray(data.tasks))throw Error('Обновите список сценариев.');
 const legacy=['ab','ps'].includes(t.game_kind),tasksApi=legacy?'mg_tasks':'ng_tasks';
 const api=legacy?t.game_kind+'_api':'ng_api';
 if(!prior&&t.game_kind==='ps'&&t.settings.rounds!==data.settings.rounds)throw Error('Число обойм изменилось. Обновите список сценариев.');
 let run=prior;
 if(!run){
  const options={...data.settings,title:data.settings.title||data.title,kind:t.game_kind};
  if(values)options.names=values;
  if(minutes!=null)options.minutes=minutes;
  const created=await BankAuth.rpc(api,{op:'create',payload:legacy?{title:options.title}:options},true);
  run={game_id:created.id,game_kind:t.game_kind,host_token:created.hostToken,template_id:t.id,created_at:new Date().toISOString(),pending:true,minutes:options.minutes};
  store.save(run);
 }
 const params={k:t.game_kind,g:run.game_id,t:run.host_token};
 if(legacy&&!run.configured){
  const timing=t.game_kind==='ps'?{interval:run.minutes/data.settings.rounds}:{minutes:run.minutes};
  const config={game:run.game_id,token:run.host_token};
  await BankAuth.rpc(api,{...config,op:'configure',payload:{...data.settings,...timing}},true);
  await BankAuth.rpc(api,{...config,op:'delivery',payload:{online:data.settings.online}},true);
  run={...run,configured:true};store.save(run);
 }
 const rows=data.tasks.map(({bank_id,bank_version,...r})=>r);
 const state=await BankAuth.rpc(tasksApi,{...params,op:'get'},true);
 if(state.locked)throw Error('Сессия уже запущена.');
 if(state.rows.every(r=>!r.content.condition&&!r.content.images?.length&&r.content.kind!=='cutting')){
  await BankAuth.rpc(tasksApi,{...params,op:'save',payload:{rows}},true);
 }
 const check=await BankAuth.rpc(tasksApi,{...params,op:'get'},true);
 if(check.rows.length!==rows.length||rows.some((r,i)=>['condition','key','mode','kind'].some(k=>(r.content[k]??'')!==(check.rows[i].content[k]??''))))throw Error('Проверьте задания в недавних запусках. Сохранённые данные не перезаписаны.');
 store.save({...run,pending:false});
 return {id:run.game_id,kind:t.game_kind,hostToken:run.host_token,template_id:t.id};
}
// Only invitation codes go in the URL fragment. No teacher credentials or tasks in the URL.
const invitation=(op,ref)=>BankAuth.rpc('mg_invite',{op,ref},true);
function shareControls(t){
 const details=el('details'),body=el('div'),msg=el('p');
 details.className='mg-share';
 details.append(el('summary','Поделиться сценарием'),body,msg);
 msg.setAttribute('role','status');
 const notice='Любой, кто войдёт по ссылке, сможет скопировать задачи, правильные ответы и настройки. Отправляйте ссылку только коллегам. Названия команд, результаты и ссылки ведущего не передаются.';
 let revision=0;
 async function update(op){
  const n=++revision;
  body.replaceChildren();msg.textContent='Проверяем ссылку…';
  try{
   const {code}=await invitation(op,t.id);
   if(n!==revision)return;
   msg.textContent=op==='disable'?'Ссылка отключена. Полученные ранее копии остаются у коллег.':'';
   body.append(el('p',notice));
   if(!code){
    const enable=el('button','Создать ссылку для коллег');
    enable.onclick=()=>update('enable');body.append(enable);
   }else{
    const link=new URL('saved-games.html?v=invites-1',location.href);link.hash='invite='+code;
    const field=el('input'),copy=el('button','Скопировать ссылку'),off=el('button','Отключить ссылку');
    field.readOnly=true;field.value=link.href;
    field.setAttribute('aria-label','Ссылка на копию сценария «'+t.title+'»');
    field.onclick=()=>field.select();
    copy.onclick=async()=>{
     try{await navigator.clipboard.writeText(link.href);if(n===revision)msg.textContent='Ссылка скопирована.'}
     catch{field.focus();field.select();msg.textContent='Скопируйте выделенную ссылку вручную.'}
    };
    off.onclick=()=>{if(window.confirm('Отключить ссылку? Новые копии по ней получить не удастся. Уже полученные копии останутся у коллег.'))update('disable')};
    body.append(field,copy,off,el('p','После изменения или переименования сценария создайте новую ссылку. Отключение ссылки не удаляет полученные копии.'));
   }
  }catch(e){if(n===revision){msg.textContent=e.message;const retry=el('button','Проверить ссылку');retry.onclick=()=>update('status');body.append(retry)}}
 }
 details.ontoggle=()=>{if(details.open)update('status');else{revision++;body.replaceChildren();msg.textContent=''}};
 return details;
}
function inviteCode(){
 const code=new URLSearchParams(g.location?.hash?.slice(1)||'').get('invite');
 return code===null?null:/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(code)?code:'';
}
async function receive(box,code,active,finish){
 if(!code){box.append(el('p','Ссылка неполная. Попросите коллегу прислать её целиком.'));return}
 box.append(el('p','Открываем приглашение…'));
 try{
  const p=await invitation('preview',code);
  if(!active())return;
  const accept=el('button',p.mine?'Открыть мой сценарий':'Добавить в «Мои сценарии»');
  accept.classList.add('mg-primary');
  const message=el('p');message.setAttribute('role','status');
  box.replaceChildren(el('h2',p.title),el('p',names[p.kind]+' · Задач в сценарии — '+p.count),
   el('p',p.mine?'Это ваш сценарий. Ссылка для коллег активна.':'Вы получите личную копию с задачами и ответами. Если она уже есть, откроется ваша копия. Игру можно будет настроить и запустить отдельно.'),accept,message);
  accept.onclick=async()=>{
   accept.disabled=true;message.textContent='Открываем сценарий…';
   try{
    const r=await invitation('copy',code);
    if(active())await finish(r.id,p.mine);
   }catch(e){message.textContent=e.message;accept.disabled=false}
  };
 }catch(e){if(active())box.replaceChildren(el('p',e.message))}
}
function list(parent){const status=el('p'),auth=el('div'),items=el('div'),recent=el('details');status.setAttribute('role','status');recent.append(el('summary','Недавние запуски · ссылки ведущего'));const inbox=el('aside');inbox.className='mg-invite';inbox.hidden=true;parent.append(auth,status,items,recent);parent.insertBefore(inbox,status);let generation=0,pending={};try{pending=JSON.parse(localStorage.getItem('mg-pending-launch')||'{}')}catch(e){}const setPending=()=>{try{localStorage.setItem('mg-pending-launch',JSON.stringify(pending))}catch(e){}};
async function reload(selected,mine){
const current=++generation,code=inviteCode();inbox.hidden=code===null;inbox.replaceChildren();items.replaceChildren();recent.replaceChildren(el('summary','Недавние запуски · ссылки ведущего'));const session=await BankAuth.session();if(current!==generation)return;
if(!session){if(code!==null)inbox.append(el('p','Войдите или зарегистрируйтесь, чтобы получить копию сценария. После входа откройте эту ссылку ещё раз, если приглашение не появилось.'));status.textContent='Войдите, чтобы открыть личные сценарии.';return}if(code!==null)receive(inbox,code,()=>current===generation&&code===inviteCode(),async(id,own)=>{
 history.replaceState(null,'',location.pathname+location.search);await reload(id,own);
});
status.textContent='Загружаем сценарии…';const data=await rpc('list');if(current!==generation)return;status.textContent=data.length?'Выберите сценарий для подготовки или нового запуска.':'Пока нет сценариев. В интерфейсе ведущего сохраните игру кнопкой «Сохранить игру как сценарий».';if(selected){
 let pos=data.findIndex(x=>x.id===selected);
 if(pos<0){
  for(const group of ['ng','mg']){
   try{
    const item=await BankAuth.rpc(group+'_templates',{op:'get',payload:{id:selected}},true);
    if(current!==generation)return;
    if(group==='ng')ngTemplates.add(selected);
    data.unshift({...item,task_count:item.tasks.length});pos=0;break;
   }catch{}
  }
 }
 if(current!==generation)return;
 if(pos>=0)data.unshift(...data.splice(pos,1));
 status.textContent=pos<0?'Обновите список сценариев.':mine?'Ваш сценарий открыт.':'Копия в «Моих сценариях». Выберите настройки и нажмите «Создать новую игру».';
}
for(const t of data){const card=el('article'),s=t.settings,progress=t.task_status;card.append(el('h2',t.title),el('p',names[t.game_kind]+' · '+t.task_count+' позиций'+(s.names?' · '+s.names.length+' команд':'')+(s.minutes?' · '+s.minutes+' минут':'')+(s.rounds?' · '+s.rounds+' обойм, интервал '+s.interval+' мин':'')+(s.themes?' · поле '+s.themes+' × '+s.tasks:'')),el('p',progress?summary(progress):'Откройте просмотр, чтобы проверить заполненность задач.'));const incomplete=progress&&progress.ready<progress.total;if(incomplete)card.append(el('p','Черновик: есть пустые условия или отсутствуют ключи проверки. Заполните задачи перед стартом.'));card.append(el('p',s.online?'Ответы онлайн':'Ответы на бумаге'));const view=el('button','Посмотреть задачи');view.onclick=async()=>{view.disabled=true;try{await preview(t.id)}catch(e){status.textContent=e.message}finally{view.disabled=false}};const uid=session.user.id,waiting=localRuns(uid).data.find(x=>x.pending&&x.template_id===t.id),resuming=waiting||pending[t.id],readMinutes=resuming?null:duration(card,t),readNames=resuming?null:roster(card,t);
if(readMinutes)card.append(el('p','Изменения действуют только для этой игры. При изменении параметров ссылка ведущего сохранится на этом устройстве.'));
if(waiting)card.append(el('p','Продолжить перенос задач в уже созданную игру.'));
const launch=el('button',waiting||pending[t.id]?'Повторить незавершённый запуск':incomplete?'Создать игру для заполнения задач':'Создать новую игру');launch.onclick=async()=>{launch.disabled=true;try{
const minutes=readMinutes?.(),values=readNames?.();
if(waiting||values||minutes){
 const game=await launchRoster(t,values,uid,minutes);
 remember(game);location.href=url(game);return;
}
pending[t.id]||=crypto.randomUUID();setPending();const r=await rpc('launch',{id:t.id,request:pending[t.id]});delete pending[t.id];setPending();remember(r);location.href=url(r)}catch(e){status.textContent=e.message;launch.disabled=false;launch.textContent='Повторить запуск';if(localRuns(uid).data.some(x=>x.pending&&x.template_id===t.id))safe();if(readMinutes||readNames||waiting)window.alert(e.message)}};const rename=el('button','Переименовать');rename.onclick=()=>ReviewGrid.open({title:'Название сценария',fields:[{name:'title',label:'Название',value:t.title}],actions:[{label:'Сохранить',run:async v=>{await rpc('rename',{id:t.id,title:v.title});await reload()}}]});const remove=el('button','Удалить сценарий');remove.onclick=()=>TaskManager.confirmBox('Удалить сценарий «'+t.title+'»?',async()=>{await rpc('delete',{id:t.id});delete pending[t.id];setPending();await reload()});const more=el('details');more.className='mg-scenario-more';more.append(el('summary','Действия со сценарием'),rename,remove);card.className='mg-scenario-card';launch.classList.add('mg-primary');card.append(launch,view,(g.SharedScenarios?.controls(t)||shareControls(t)),more);items.append(card);if(t.id===selected){card.tabIndex=-1;card.focus()}}const runs=[...localRuns(session.user.id).data,...await rpc('recent')].sort((a,b)=>String(b.created_at).localeCompare(String(a.created_at)));if(current!==generation)return;for(const r of runs){const p=el('p'),a=el('a',names[r.game_kind]+' · '+new Date(r.created_at).toLocaleString('ru-RU'));a.href=url(r);p.append(a);if(r.game_id&&localRuns(session.user.id).data.some(x=>x.game_id===r.game_id))p.append(' · на этом устройстве');recent.append(p)}}
const safe=()=>reload().catch(e=>status.textContent=e.message);g.addEventListener?.('hashchange',safe);BankAuth.mount(auth,{message:s=>status.textContent=s,onChange:safe});const refresh=el('button','Обновить список');refresh.onclick=safe;parent.insertBefore(refresh,items);safe();}

g.SavedGames={mount,list,url,taskStatus,summary};
})(window);
