/* The trip planner. It has two halves: kpTrip() works out a plan from the answers and is the same every time, so a link always shows the same plan.
   The rest draws it. Nothing here knows a homestay's or a driver's phone number, because the website never receives them. */
(root=>{
const PAIR=(L,a,b)=>L[a+'|'+b]||L[b+'|'+a]||{h:5},clock=m=>{m=Math.round(m/5)*5;const h=Math.floor(m/60)%24,x=m%60;return(h%12||12)+(x?':'+String(x).padStart(2,'0'):'')+(h<12?' am':' pm')};
const addDay=(d,n)=>new Date(Date.parse(d+'T00:00:00Z')+n*864e5).toISOString().slice(0,10),day=(d,o={weekday:'long',day:'numeric',month:'long'})=>new Date(d+'T00:00:00Z').toLocaleDateString('en-IN',{...o,timeZone:'UTC'});
/* sunrise and sunset in the hills (27.1 N, 88.4 E), in minutes after midnight, India time */
const sun=d=>{const n=Math.floor((Date.parse(d+'T00:00:00Z')-Date.parse(d.slice(0,4)+'-01-01T00:00:00Z'))/864e5)+1,r=Math.PI/180,b=2*Math.PI*(n-81)/364,eq=9.87*Math.sin(2*b)-7.53*Math.cos(b)-1.5*Math.sin(b),dec=23.45*Math.sin(b),w=Math.acos((Math.cos(90.83*r)-Math.sin(27.1*r)*Math.sin(dec*r))/(Math.cos(27.1*r)*Math.cos(dec*r)))/r,noon=720+4*(82.5-88.4)-eq;return{up:noon-4*w,down:noon+4*w}};
const perms=a=>a.length<2?[a]:a.flatMap((x,i)=>perms([...a.slice(0,i),...a.slice(i+1)]).map(p=>[x,...p]));
const add=(a,b,n=1)=>[a[0]+b[0]*n,a[1]+b[1]*n],list=a=>a.length<2?a.join(''):a.slice(0,-1).join(', ')+' and '+a[a.length-1];

function kpTrip(o,T,V,stays=[]){
  const view=id=>V.places.find(v=>v.id===id),B=T.bases,month=+o.start.slice(5,7),warn=[],N=o.nights,P=o.people,used=new Set();
  let want=o.areas.filter(k=>B[k]);
  if(!o.indian&&want.some(k=>B[k].indian)){want=want.filter(k=>!B[k].indian);warn.push('The Silk Route is open only to Indian citizens, so it is not in this plan.')}
  if(!want.length)want=(o.kinds.includes('lake')?['gangtok','kalimpong','darjeeling','pelling','south']:['kalimpong','darjeeling','gangtok','pelling','south']).slice(0,Math.max(1,Math.floor(N/2)));
  if(want.includes('north')&&!want.includes('gangtok'))want.push('gangtok');
  const keep=[],left=[];for(const k of[...want].sort((a,b)=>(a==='north')-(b==='north'))){const need=[...keep,k].reduce((t,k)=>t+(k==='north'?3:2),0);need<=Math.max(2,N)?keep.push(k):left.push(k)}
  if(left.length)warn.push(`${N} ${N===1?'night is':'nights are'} short for everything you chose, so we left out ${list(left.map(k=>B[k].name))}. Each place needs about 2 nights.`);
  // the shortest way round, starting and ending in the plains
  const main=keep.filter(k=>k!=='north');let best=null;for(const p of perms(main)){let h=0,a='njp';for(const k of[...p,'njp']){h+=PAIR(T.legs,a,k).h;a=k}if(!best||h<best.h-.01)best={h,p}}
  const route=best.p.flatMap(k=>k==='gangtok'&&keep.includes('north')?['gangtok','north']:[k]),town=k=>B[k].town||B[k].name;
  const fits=id=>T.days[id].stops.reduce((s,[v])=>{const x=view(v);return s+(x.months.includes(month)?1:-1.5)+x.kinds.filter(k=>o.kinds.includes(k)).length*.8},0)/Math.sqrt(T.days[id].stops.length);
  const pool=Object.fromEntries(route.map(k=>[k,B[k].days.map((d,i)=>({d,s:fits(d)-i*.25})).sort((a,b)=>b.s-a.s).map(x=>x.d)]));
  const night=Object.fromEntries(route.map(k=>[k,Math.min(2,N)]));let spare=N-route.reduce((t,k)=>t+night[k],0)-(route.includes('north')?1:0);
  while(spare>0){const k=route.filter(k=>k!=='north'&&night[k]-1<pool[k].length).sort((a,b)=>(night[a]-pool[a].length)-(night[b]-pool[b].length)||night[a]-night[b])[0];if(!k)break;night[k]++;spare--}
  if(spare>0)night[route.find(k=>k!=='north')]+=spare;
  const days=[],small=P<=4,cars=small?1:Math.ceil(P/6),kind=small?'small':'big';let ride=[0,0],local=[0,0],seat=[0,0],permit=[0,0],northStay=0;
  const stayName=k=>{const a=B[k].area==='kalimpong'?'Kalimpong':B[k].area==='darjeeling'?'Darjeeling':B[k].area==='kurseong'?'Kurseong':'';return stays.find(y=>y.area===a&&(!y.max_guests||y.max_guests>=P))};
  const leg=(a,b)=>{const l=PAIR(T.legs,a,b);if([a,b].includes('north')){return l}
    if(o.shared&&l.seat)seat=add(seat,l.seat,P);else ride=add(ride,l[kind]||T.hour[kind].map(x=>x*l.h),cars);return l};
  const move=(from,to,date,n)=>{const l=leg(from,to),S=sun(date),items=[],pts=[];let t=n===0?(o.late?840:600):510;
    const last=to==='njp',nm=k=>k==='njp'?'NJP or Bagdogra':town(k);if(last)t=Math.min(t,480);
    items.push({t,text:n===0?`Leave NJP station or Bagdogra airport for ${nm(to)}`:`Leave ${nm(from)} for ${nm(to)}`,small:o.shared&&l.seat?'Shared jeep. Go early, because seats fill by the afternoon.':'About '+(l.h+'').replace('.5','½').replace(/^0/,'')+' hours on hill roads'});
    let gone=l.h*60,ate=false;const via=(l.via||[]).filter(v=>!used.has(v)&&!(o.shared&&l.seat)&&!last),step=gone/(via.length+1);
    for(const v of via){t+=step;if(!ate&&t>=750){items.push({t,text:'Lunch on the way'});t+=45;ate=true}used.add(v);items.push({t,id:v,name:view(v).name,small:view(v).see});pts.push(view(v).map);t+=30}
    if(!ate&&t<810&&t+(via.length?step:gone)>810){items.push({t:Math.max(t,780),text:'Lunch on the way'});t+=45}
    t+=via.length?step:gone;items.push({t,text:last?'Reach NJP or Bagdogra':`Reach ${nm(to)} and check in`,small:last?`Book a train or flight that leaves after ${clock(Math.ceil((t+150)/30)*30)}, in case of traffic or rain.`:''});
    const ev=!last&&B[to].evening;if(ev&&!used.has(ev)&&t<S.down-70){used.add(ev);items.push({t:Math.max(t+45,S.down-50),id:ev,name:view(ev).name,small:'A short walk or drive before dark. The sun sets at about '+clock(S.down)+'.'});pts.push(view(ev).map)}
    days.push({date,title:last?'Down to the plains':'To '+nm(to),base:last?null:to,items,go:[from==='njp'?'New Jalpaiguri railway station':B[from].map,...pts,last?'New Jalpaiguri railway station':B[to].map],note:to==='north'?'You need a North Sikkim permit and a registered operator with its own vehicle. Roads can close after rain or snow, so ask the evening before.':to==='silk'?'You need a Silk Route permit, for Indian citizens only.':''})};
  let from='njp',n=0;
  for(const k of route){move(from,k,addDay(o.start,n),n);n++;
    for(let i=1;i<night[k];i++){const date=addDay(o.start,n),S=sun(date),free=pool[k].filter(d=>!days.some(x=>x.plan===d)&&T.days[d].stops.some(([v])=>!used.has(v))),turn=(o.swap||{})[n]||0,id=free.length?free[turn%free.length]:null,d=id&&T.days[id];n++;
      if(!d){days.push({date,title:'A slow day',base:k,items:[{t:540,text:'Late breakfast, a walk round the village and an early night'}],go:null});continue}
      const items=[],pts=[];let ate=false,t=d.sunrise?S.up-25-d.stops[0][1]:d.start||510;if(!d.sunrise&&d.car!=='half'&&t>480)t=480;const t0=t;items.push({t,text:'Leave '+town(k),small:d.sunrise?`The sun rises at about ${clock(S.up)}. Take a warm jacket and a torch.`:''});
      for(const[v,go,stop,eve]of d.stops){t+=go;if(used.has(v)||!o.indian&&T.indian_only.includes(v))continue;t=Math.max(t,T.open[v]||0);if(eve&&t<S.down-55){if(!ate){items.push({t:Math.max(t,765),text:'Lunch and a slow afternoon'});ate=true}t=S.down-55}if(d.sunrise&&!ate&&items.length===3){items.push({t,text:'Breakfast'});t+=45}if(!ate&&t>=745&&t0<700){items.push({t,text:'Lunch'});t+=50;ate=true}const x=view(v);used.add(v);items.push({t,id:v,name:x.name,small:x.see});pts.push(x.map);t+=stop;if(!x.months.includes(month))(days.off=days.off||new Set()).add(x.name)}
      t+=d.back;items.push({t,text:'Back in '+town(k)});
      if(t>S.down+60)items[items.length-1].small='The last part of the drive is after dark.';
      days.push({date,title:d.title,base:k,plan:id,items,go:[B[k].map,...pts,B[k].map],note:d.permit||'',swap:free.length>1?n-1:0});
      local=add(local,T.car[d.car][kind],cars);if(d.car==='tsomgo')permit=add(permit,T.tsomgo_permit,P)}
    if(k==='north'){if(o.shared){seat=add(seat,T.north.seat,P);northStay=night[k]}else ride=add(ride,T.north.car,Math.ceil(P/6))}
    from=k;
    // the road from Lachung is long, so the trip rests one night in Gangtok before it goes on
    if(k==='north'){move('north','gangtok',addDay(o.start,n),n);n++;from='gangtok'}}
  move(from,'njp',addDay(o.start,n),n);
  const nights=N-northStay,rows=[];
  rows.push({k:`Rooms and meals, ${nights} ${nights===1?'night':'nights'}`,v:[o.room*P*nights,o.room*P*nights],s:`₹${o.room.toLocaleString('en-IN')} a person a night, for ${P}`});
  if(seat[1])rows.push({k:'Shared jeeps',v:seat,s:northStay?'Seats between towns, and the North Sikkim group trip with its rooms and meals':'Seats between towns'});
  if(ride[1])rows.push({k:'Private car between towns',v:ride,s:`${cars>1?cars+' cars':small?'One small car':'One big car'}${keep.includes('north')&&!o.shared?', with the North Sikkim car':''}`});
  if(local[1])rows.push({k:'Private car for sightseeing',v:local,s:'Usually a local car, separate from the one that brings you'});
  if(permit[1])rows.push({k:'Permit help for Tsomgo',v:permit,s:'What agents usually ask'});
  rows.push({k:'Snacks, tickets and extras',v:[o.extra*P*(N+1),o.extra*P*(N+1)],s:`₹${o.extra} a person a day`});
  const total=rows.reduce((t,r)=>add(t,r.v),[0,0]).map(x=>Math.round(x/100)*100);
  if([6,7,8,9].includes(month))warn.unshift('This is the monsoon. Cloud hides most views, and rain can close hill roads. October to April is much better.');
  else if(days.off?.size)warn.push(`${day(o.start,{month:'long'})} is not the best month for ${list([...days.off].slice(0,4))}. You can still go, but the view is less sure.`);
  if(route.includes('north')&&[12,1,2].includes(month))warn.push('From mid-December to February, snow often closes the road beyond Yumthang.');
  if(days.some(d=>d.items.some(i=>i.id==='tiger-hill')))warn.push('Tiger Hill: check that it is open and ask about the car coupon the day before.');
  if(!o.indian&&route.some(k=>['gangtok','north','south','pelling'].includes(k)))warn.push('Visitors from other countries need a permit for Sikkim, which you can get at the border post or before you travel.');
  return{days,rows,total,warn,route,names:route.map(k=>B[k].name),night,stay:Object.fromEntries(route.map(k=>[k,stayName(k)])),swapped:o.swap}}
const mapLink=g=>{const e=encodeURIComponent,m=g.slice(1,-1);return`https://www.google.com/maps/dir/?api=1&origin=${e(g[0])}&destination=${e(g[g.length-1])}${m.length?'&waypoints='+e(m.slice(0,8).join('|')):''}&travelmode=driving`};
root.kpTrip=kpTrip;root.kpTripTools={clock,day,addDay,sun,mapLink,list};
if(typeof document==='undefined')return;

/* ---------- the page ---------- */
const D=document,f=D.getElementById('tf');if(!f)return;const $=i=>D.getElementById(i),J=JSON.parse($('tdata').textContent),C=window.KALIMPAHAR||{},T=s=>String(s??'').replace(/[&<>"']/g,c=>'&#'+c.charCodeAt(0)+';'),rs=n=>'₹'+Math.round(n).toLocaleString('en-IN'),range=v=>v[0]===v[1]?rs(v[0]):rs(v[0])+' to '+rs(v[1]);
const today=()=>new Date(Date.now()+198e5).toISOString().slice(0,10),q=new URLSearchParams(location.search);let plan=null,ans=null,swap={};
$('tStart').min=today();$('tStart').max=addDay(today(),500);$('tStart').value=addDay(today(),21);
const boxes=n=>[...f.querySelectorAll(`[name=${n}]`)];
/* the answers live in the address, so the plan can be sent to a friend */
const put=()=>{const u=new URLSearchParams({d:ans.start,n:ans.nights,p:ans.people,r:ans.room,x:ans.extra});if(ans.budget)u.set('b',ans.budget);if(ans.areas.length)u.set('a',ans.areas.join('.'));if(ans.kinds.length)u.set('k',ans.kinds.join('.'));if(ans.shared)u.set('sh',1);if(ans.late)u.set('l',1);if(!ans.indian)u.set('i',0);const s=Object.entries(swap).filter(e=>e[1]);if(s.length)u.set('w',s.map(e=>e.join('-')).join('.'));return u};
const read=()=>{const n=(i,a,b)=>{const v=+$(i).value.replace(/[₹,\s]/g,'');return Number.isFinite(v)?Math.min(b,Math.max(a,Math.round(v))):a};return{start:$('tStart').value,nights:n('tNights',1,14),people:n('tPeople',1,30),budget:n('tBudget',0,9e6),room:n('tRoom',0,50000),extra:n('tExtra',0,20000),areas:boxes('tArea').filter(b=>b.checked).map(b=>b.value),kinds:boxes('tKind').filter(b=>b.checked).map(b=>b.value),shared:$('tShared').checked,late:$('tLate').checked,indian:$('tIndian').checked,swap}};
const words=()=>[`Trip to ${list(plan.names)}`,`${day(ans.start)}, ${ans.nights} nights, ${ans.people} people`,`About ${range(plan.total)}${ans.budget?', budget '+rs(ans.budget):''}`,'',...plan.days.map((d,i)=>`Day ${i+1}, ${day(d.date,{day:'numeric',month:'short'})}: ${d.title}`)].join('\n');
const link=()=>(location.origin.startsWith('http')?location.origin:'https://kalimpahar.com')+'/plan?'+put();
function verdict(){const b=ans.budget,[lo,hi]=plan.total;if(!b)return['','Add your budget above and we will tell you if it fits.'];if(b>=hi)return['good',`Your ${rs(b)} covers this trip, with about ${rs(b-hi)} or more to spare.`];if(b>=lo)return['ok',`Your ${rs(b)} can cover this, if the car fares are on the lower side.`];
  const tips=[];if(!ans.shared){const s=kpTrip({...ans,shared:true},J.trips,J.views,J.stays),save=lo-s.total[0];if(save>500)tips.push(`shared jeeps between towns would save about ${rs(save)}`)}if(ans.nights>3){const s=kpTrip({...ans,nights:ans.nights-1,swap:{}},J.trips,J.views,J.stays),save=lo-s.total[0];if(save>500)tips.push(`one night less would save about ${rs(save)}`)}
  return['short',`This is about ${rs(lo-b)} more than your ${rs(b)}.${tips.length?' '+(t=>t[0].toUpperCase()+t.slice(1))(list(tips))+'.':' A shorter trip or fewer places would bring it down.'}`]}
function draw(){
  const[vc,vt]=verdict(),y=k=>plan.stay[k],seen=new Set();
  $('tOut').innerHTML=`<section class="tsum"><div class="wrap"><div><h2 tabindex="-1" id="tH">${ans.nights} ${ans.nights===1?'night':'nights'} in ${T(list(plan.names))}</h2><p class="lead">${T(day(ans.start))} to ${T(day(addDay(ans.start,ans.nights)))}, for ${ans.people}</p></div>
  <div class="tcost"><p class="tt"><b>${range(plan.total)}</b> for everyone</p><p class="note">${rs(plan.total[0]/ans.people)} to ${rs(plan.total[1]/ans.people)} a person. Trains and flights are not included.</p><p class="tv ${vc}">${T(vt)}</p><details><summary>See where it goes</summary><div><dl class="spec" style="margin:0">${plan.rows.map(r=>`<div><dt>${T(r.k)}<small>${T(r.s)}</small></dt><dd>${range(r.v)}</dd></div>`).join('')}</dl><p class="note" style="margin-top:12px">An estimate from published fares, checked in ${T(J.trips.checked)}. We confirm the real price with the homestay and the driver before you say yes.</p></div></details></div></div></section>
  ${plan.warn.length?`<div class="wrap"><ul class="twarn">${plan.warn.map(w=>`<li>${T(w)}</li>`).join('')}</ul></div>`:''}
  <ol class="wrap tdays">${plan.days.map((d,i)=>{const s=d.base&&y(d.base),first=d.base&&!seen.has(d.base);if(d.base)seen.add(d.base);return`<li><div class="tday"><p class="at">Day ${i+1}</p><h3>${T(d.title)}</h3><p class="note">${T(day(d.date))}</p></div><div><ol class="tl">${d.items.map(x=>`<li${x.id?' class="v"':''}><time>${clock(x.t)}</time><div>${x.id?`<a href="/viewpoints/${x.id}">${T(x.name)}</a>`:`<b>${T(x.text)}</b>`}${x.small?`<span>${T(x.small)}</span>`:''}</div></li>`).join('')}</ol>${d.note?`<p class="box tnote">${T(d.note)}</p>`:''}${d.base?`<p class="tsleep"><b>Sleep in ${T(J.trips.bases[d.base].town||J.trips.bases[d.base].name)}.</b> ${s?`<a href="/stay/${s.id}">${T(s.name)}</a>, if it has room`:first?'We will suggest a homestay for you':''}</p>`:''}<p class="acts">${d.go?`<a class="btn line small" href="${T(mapLink(d.go))}" target="_blank" rel="noopener">See the route in Google Maps</a>`:''}${d.swap?`<button class="btn line small" type="button" data-swap="${d.swap}">Show me another day</button>`:''}</p></div></li>`}).join('')}</ol>
  <section class="askband" id="tAsk"><div class="wrap duo"><div><h2>Shall we arrange it?</h2><p class="lead" style="margin-top:14px">Send us this plan. We ask the homestays and a driver, then message you on WhatsApp with the real price. Nothing is booked, and there is nothing to pay now.</p><p class="acts" style="margin-top:22px"><a class="btn line" id="tShare" target="_blank" rel="noopener">Send the plan to a friend</a><button class="btn line" type="button" id="tPrint">Print or save it</button></p></div><div><form id="tSend" novalidate><label>Your name<input type="text" id="tName" autocomplete="name" maxlength="60"></label><label>WhatsApp number<input type="tel" id="tPhone" autocomplete="tel" inputmode="tel" maxlength="16" placeholder="10-digit number"></label><label>Anything we should know? <span class="opt">(optional)</span><textarea id="tMsg" rows="3" maxlength="500" placeholder="Children, older parents, food, train time"></textarea></label><label class="ok"><input type="checkbox" id="tOk"><span>Kalimpahar may message me on WhatsApp about this trip, and tell the homestays and driver my name, dates and group size.</span></label><p id="tErr" class="err" role="alert" hidden></p><button class="btn" type="submit">Send my plan</button><p class="note"><a href="/privacy">How we look after your details</a></p></form><div id="tDone" tabindex="-1" hidden><div class="pass"><p id="tWho"></p><p class="code" id="tCode"></p><p>Keep this code. We use it when we message you.</p></div><p class="lead" id="tStep"></p><p class="acts" style="margin-top:18px"><a class="btn sun" id="tWa" target="_blank" rel="noopener">Send on WhatsApp</a></p></div></div></div></section>`;
  $('tShare').href='https://wa.me/?text='+encodeURIComponent(words()+'\n\n'+link());$('tPrint').onclick=()=>{D.querySelectorAll('.tsum details').forEach(d=>d.open=true);print()};$('tSend').onsubmit=send}
function make(go){ans=read();if(!ans.start||ans.start<today())return err('Choose the day you arrive.');$('tE').hidden=true;plan=kpTrip(ans,J.trips,J.views,J.stays);draw();$('tOut').hidden=false;try{history.replaceState(null,'',location.pathname+'?'+put())}catch{}if(go){$('tH').focus({preventScroll:true});$('tOut').scrollIntoView({behavior:matchMedia('(prefers-reduced-motion:reduce)').matches?'auto':'smooth'})}}
const err=m=>{$('tE').textContent=m;$('tE').hidden=false;$('tStart').focus()};
async function send(e){
  e.preventDefault();const er=$('tErr'),n=$('tName').value.trim(),ph=$('tPhone').value.replace(/\D/g,'').replace(/^(?:0|91)(?=\d{10}$)/,''),bad=(i,m)=>{er.textContent=m;er.hidden=false;$(i).focus()};er.hidden=true;
  if(!n)return bad('tName','Please enter your name.');if(!/^[6-9]\d{9}$/.test(ph))return bad('tPhone','Please enter a 10-digit Indian mobile number.');if(!$('tOk').checked)return bad('tOk','Please tick the box so we can message you.');
  const b=$('tSend').querySelector('[type=submit]');b.disabled=true;b.textContent='Sending...';let r=null,from='';try{from=q.get('s')||sessionStorage.getItem('kp-from')||''}catch{}
  try{r=await window.kpSend('submit_trip',{p_name:n,p_phone:ph,p_start:ans.start,p_nights:ans.nights,p_people:ans.people,p_budget:ans.budget||null,p_low:plan.total[0],p_high:plan.total[1],p_places:plan.names.join(', '),p_plan:words(),p_query:String(put()),p_message:$('tMsg').value.trim(),p_source:from.slice(0,40),p_consent:true})}catch{}
  b.disabled=false;b.textContent='Send my plan';const ok=r?.status==='ok';$('tWho').textContent=ok?'Plan sent, '+n:n;$('tCode').textContent=ok?r.code:window.KP_PREVIEW?'Preview':'Almost done';$('tStep').textContent=ok?'We will ask the homestays and a driver, and message you on WhatsApp. Please wait for our message before you buy tickets.':'That did not save. Please send it on WhatsApp instead.';
  $('tWa').hidden=ok;$('tWa').href='https://wa.me/'+C.whatsapp+'?text='+encodeURIComponent(`Hello Kalimpahar, this is ${n}, +91 ${ph}.\n\n${words()}\n\n${link()}`);$('tSend').hidden=true;$('tDone').hidden=false;$('tDone').focus()}
f.addEventListener('submit',e=>{e.preventDefault();swap={};make(true)});
D.addEventListener('click',e=>{const b=e.target.closest('[data-swap]');if(!b)return;const i=b.dataset.swap;swap={...swap,[i]:(swap[i]||0)+1};make(false);D.querySelector(`[data-swap="${i}"]`)?.focus()});
if(q.get('d')){const set=(i,k)=>{if(q.get(k)!=null)$(i).value=q.get(k)};if(/^\d{4}-\d\d-\d\d$/.test(q.get('d'))&&q.get('d')>=today())$('tStart').value=q.get('d');set('tNights','n');set('tPeople','p');set('tRoom','r');set('tExtra','x');set('tBudget','b');const a=(q.get('a')||'').split('.'),k=(q.get('k')||'').split('.');boxes('tArea').forEach(b=>b.checked=a.includes(b.value));boxes('tKind').forEach(b=>b.checked=k.includes(b.value));$('tShared').checked=q.get('sh')==='1';$('tLate').checked=q.get('l')==='1';$('tIndian').checked=q.get('i')!=='0';for(const w of(q.get('w')||'').split('.')){const[i,n]=w.split('-').map(Number);if(i&&n)swap[i]=n}make(false)}
else if(q.get('a')){const a=q.get('a').split('.');boxes('tArea').forEach(b=>b.checked=a.includes(b.value))}
})(typeof window==='undefined'?globalThis:window);
