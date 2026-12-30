{
let P=window.PRODUCTS||[],S=window.KP_SETTINGS||{};
const C=window.KALIMPAHAR||{},K=window.KP,D=document,$=(s,e=D)=>e.querySelector(s),$$=(s,e=D)=>[...e.querySelectorAll(s)];
const by=id=>P.find(p=>p.id===id),sells=K.inStock,rs=K.rs,size=p=>p.net_weight_g?K.grams(p.net_weight_g):'';
const el=(t,k,x)=>{const e=D.createElement(t);if(k)e.className=k;if(x!=null)e.textContent=x;return e};
const wa=t=>'https://wa.me/'+C.whatsapp+'?text='+encodeURIComponent(t);
const phone=v=>v.replace(/\D/g,'').replace(/^(?:0|91)(?=\d{10}$)/,''),good=v=>/^[6-9]\d{9}$/.test(v);
let list={};try{list=JSON.parse(localStorage.getItem('kp-list'))||{}}catch{}
for(const k in list)if(!(list[k]>0))delete list[k];
const save=()=>{try{localStorage.setItem('kp-list',JSON.stringify(list))}catch{}paint()};
window.kpSend=async(fn,body)=>{
  if(window.KP_PREVIEW)throw Error('preview');
  const r=await fetch(C.url.replace(/\/$/,'')+'/rest/v1/rpc/'+fn,{method:'POST',signal:AbortSignal.timeout(15000),headers:{apikey:C.key,'Content-Type':'application/json'},body:JSON.stringify(body)});
  if(!r.ok)throw Error(r.status);return r.json()};

/* prices and buttons, everywhere they appear */
function paint(){
  const n=Object.entries(list).reduce((a,[k,v])=>a+(by(k)?v:0),0);
  $$('.count').forEach(c=>{if(+c.textContent!==n&&n){c.classList.remove('bump');c.offsetWidth;c.classList.add('bump')}c.textContent=n;c.hidden=!n});
  $$('[data-price]').forEach(e=>{const p=by(e.dataset.price);if(p)e.textContent=K.priceText(p)});
  $$('[data-add]').forEach(b=>{const p=by(b.dataset.add);if(!p)return;const on=list[p.id];b.textContent=on?'In your list':K.buttonText(p);b.classList.toggle('in',!!on);b.classList.toggle('line',!on&&!b.classList.contains('main'));b.setAttribute('aria-label',b.textContent+': '+p.name)});
  drawer()}
const dlg=$('#list');
function drawer(){
  const ids=Object.keys(list).filter(by),box=$('#rows');box.replaceChildren(...ids.map(id=>{
    const p=by(id),r=el('div','row'),pic=el('span','pic'),im=el('img'),t=el('div');im.src=K.src(p.image_url);im.alt='';pic.style.setProperty('--t',p.tint);pic.append(im);
    t.append(el('h3','',p.name),el('p','',sells(p)?rs(p.price)+(size(p)?', '+size(p):''):K.priceText(p)));r.append(pic,t);
    if(sells(p)){const q=el('div','qty');for(const [d,l] of [[-1,'Remove one '],[1,'Add one ']]){const b=el('button','',d<0?'−':'+');b.type='button';b.setAttribute('aria-label',l+p.name);b.onclick=()=>{list[id]=Math.min(list[id]+d,p.stock_qty);if(list[id]<1)delete list[id];save()};q.append(b);if(d<0)q.append(el('span','',list[id]))}r.append(q)}
    else{const b=el('button','x');b.type='button';b.setAttribute('aria-label','Remove '+p.name);b.innerHTML='<svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true"><path d="M3 3l12 12M15 3L3 15" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/></svg>';b.onclick=()=>{delete list[id];save()};r.append(b)}
    return r}));
  const buy=ids.map(by).filter(sells),soon=ids.map(by).filter(p=>!sells(p)),sum=buy.reduce((a,p)=>a+p.price*list[p.id],0);
  $('#empty').hidden=!!ids.length;$('#order').hidden=!buy.length;ids.forEach(i=>{if(sells(by(i))&&list[i]>by(i).stock_qty)list[i]=by(i).stock_qty});$('#tell').hidden=!soon.length||$('#told').dataset.on==='1';$('#told').hidden=$('#told').dataset.on!=='1';
  if(buy.length){$('#sum').textContent=rs(sum);$('#orderGo').href=wa('Hello Kalimpahar, I would like to order:\n'+buy.map(p=>`${list[p.id]} x ${p.name}${size(p)?' '+size(p):''}, ${rs(p.price*list[p.id])}`).join('\n')+`\nTotal: ${rs(sum)} (before delivery)\n\nMy name:\nMy address and PIN code:`)}
}
const openList=()=>{drawer();if(!dlg.open)dlg.showModal()};
D.addEventListener('click',e=>{
  const a=e.target.closest('[data-add]');if(a){const id=a.dataset.add;if(!list[id]){list[id]=1;$('#told').dataset.on='';save()}openList();return}
  if(e.target.closest('[data-list]'))return openList();
  if(e.target.closest('[data-close]')||e.target===dlg)return dlg.close();
  if(e.target.closest('.menu')){const n=$('.nav'),o=n.classList.toggle('on');$('.menu').setAttribute('aria-expanded',o);return}
  if(e.target.closest('.nav a')){$('.nav').classList.remove('on');$('.menu').setAttribute('aria-expanded',false)}
  const f=e.target.closest('[data-cat]');if(f){filter(f.dataset.cat);deal();return}
  const b=e.target.closest('[data-brew]');if(b)brew(b.dataset.brew);
});
function filter(k){$$('[data-cat]').forEach(b=>b.setAttribute('aria-pressed',b.dataset.cat===k));let n=0;$$('#all .card').forEach(c=>{c.hidden=k!=='all'&&c.dataset.k!==k;n+=!c.hidden});const s=$('#shown');if(s)s.textContent=n+(n===1?' product':' products')}
const calm=matchMedia('(prefers-reduced-motion:reduce)');
const deal=()=>{if(!calm.matches)$$('#all .card:not([hidden])').slice(0,8).forEach((c,i)=>c.animate([{opacity:0,transform:'translateY(26px)'},{opacity:1,transform:'none'}],{duration:480,delay:i*45,fill:'backwards',easing:'cubic-bezier(.2,.8,.3,1)'}))};
window.kpFilter=filter;
if($('#all')){const q=new URLSearchParams(location.search).get('for');if(q&&$(`[data-cat="${CSS.escape(q)}"]`))filter(q)}

/* tell me when it opens */
$('#tell').addEventListener('submit',async e=>{
  e.preventDefault();const er=$('#tErr'),n=$('#tName').value.trim(),ph=phone($('#tPhone').value),b=$('#tell button'),fail=(i,m)=>{er.textContent=m;er.hidden=false;$(i).focus()};er.hidden=true;
  if(!n)return fail('#tName','Please enter your name.');if(!good(ph))return fail('#tPhone','Please enter a 10-digit mobile number.');if(!$('#tOk').checked)return fail('#tOk','Please tick the box so we can message you.');
  const items=Object.keys(list).filter(i=>by(i)&&!sells(by(i)));b.disabled=true;b.textContent='Saving...';let ok=false;
  try{ok=(await kpSend('submit_interest',{p_name:n,p_phone:ph,p_items:items,p_source:'website',p_consent:true})).status==='ok'}catch{}
  b.disabled=false;b.textContent='Tell me first';const t=$('#told');t.dataset.on='1';
  $('#toldMsg').textContent=ok?`Done, ${n}. We will message you on WhatsApp when ${items.length>1?'these open':by(items[0]).name+' opens'}.`:window.KP_PREVIEW?'This is a preview, so nothing was saved. On your live website this goes to your dashboard.':'That did not save. Please send it on WhatsApp instead.';
  $('#toldWa').hidden=ok||window.KP_PREVIEW;$('#toldWa').href=wa(`Hello Kalimpahar, this is ${n}. Please tell me when these open: ${items.map(i=>by(i).name).join(', ')}.`);
  if(ok){for(const i of items)delete list[i];save()}drawer()});

/* brewing guide and timer */
const B=window.BREWS||{};let left=0,total=0,tick=0,end=0;
const show=()=>{const m=Math.floor(left/60),s=String(Math.ceil(left%60)%60).padStart(2,'0'),mm=Math.ceil(left%60)===60?m+1:m;$$('.timer .t').forEach(t=>t.textContent=mm+':'+s);$$('.timer .ring').forEach(r=>r.style.strokeDashoffset=(1-(total?left/total:1))*565.5)};
function stop(){clearInterval(tick);tick=0;$$('.timer').forEach(t=>t.classList.remove('on'));$$('[data-go]').forEach(b=>b.textContent=left<=0?'Start again':left<total?'Carry on':'Start timer')}
function brew(k){const b=B[k];if(!b)return;$$('[data-brew]').forEach(x=>x.setAttribute('aria-pressed',x.dataset.brew===k));$$('.steps.live').forEach(o=>o.replaceChildren(...b.steps.map((s,i)=>{const l=el('li',D.readyState==='loading'?'':'new');l.style.setProperty('--n',i);l.append(el('span','',s));return l})));total=left=b.secs;$$('.timer .s').forEach(s=>s.textContent=b.label);stop();show()}
D.addEventListener('click',e=>{
  if(e.target.closest('[data-go]')){if(tick)return stop();if(left<=0)left=total;end=Date.now()+left*1000;$$('[data-go]').forEach(b=>b.textContent='Pause');$$('.timer').forEach(t=>t.classList.add('on'));tick=setInterval(()=>{left=Math.max(0,(end-Date.now())/1000);show();if(left<=0){stop();$$('.timer .s').forEach(s=>s.textContent='Ready. Pour it now.');try{const a=new(window.AudioContext||window.webkitAudioContext)();[0,.28].forEach(d=>{const o=a.createOscillator(),g=a.createGain();o.frequency.value=784;g.gain.setValueAtTime(.12,a.currentTime+d);g.gain.exponentialRampToValueAtTime(.001,a.currentTime+d+.5);o.connect(g).connect(a.destination);o.start(a.currentTime+d);o.stop(a.currentTime+d+.5)})}catch{}}},200)}
  if(e.target.closest('[data-reset]')){left=total;const k=$('[data-brew][aria-pressed=true]');if(k)brew(k.dataset.brew)}});
if($('[data-brew]'))brew('black');

/* contact links and footer */
$$('[data-wa]').forEach(a=>a.href=wa(a.dataset.wa));
$$('[data-tell]').forEach(a=>a.href='https://wa.me/?text='+encodeURIComponent({prebook:'I just pre-booked tea from the Kalimpong hills with Kalimpahar. There is nothing to pay now, you only say what you want: https://kalimpahar.com/prebook?s=friend',review:'I tried a tea from Kalimpong. You can see what they are bringing here: https://kalimpahar.com/?s=friend'}[a.dataset.tell]));
const links=()=>{const ig=S.instagram||C.instagram,f=S.fssai_number||C.fssai;if(/^https:\/\//.test(ig))$$('[data-ig]').forEach(a=>{a.href=ig;a.closest('li').hidden=false});if(f)$$('[data-fssai]').forEach(a=>{a.textContent='FSSAI '+f;a.hidden=false});$$('[data-offer]').forEach(e=>e.textContent=K.offer(S))};links();

/* free sample form */
const f=$('#f');if(f){
  const done=$('#done'),btn=$('button',f),src=(new URLSearchParams(location.search).get('s')||'website').slice(0,40),val=i=>$('#'+i).value.trim(),on=k=>$$(`[name=${k}]:checked`,f),one=k=>on(k)[0]?.dataset.v,txt=k=>on(k).map(x=>x.parentElement.textContent.trim()).join(', ');
  const fail=(i,m)=>{$('#err').textContent=m;$('#err').hidden=false;$('#'+i)?.focus()};
  f.addEventListener('submit',async e=>{
    e.preventDefault();$('#err').hidden=true;const n=val('name'),ph=phone(val('phone')),em=val('email');
    if(!n)return fail('name','Please enter your name.');if(!good(ph))return fail('phone','Please enter a 10-digit mobile number.');if(em&&!$('#email').checkValidity())return fail('email','Please check your email, or leave it empty.');
    if(!one('lover'))return fail('lover1','Please choose chai, coffee or both.');if(!one('milk'))return fail('milk1','Please choose how you drink your tea.');if(!one('know'))return fail('know1','Please tell us if you had heard of Kalimpong.');if(!$('#yes').checked)return fail('yes','Please tick the box so we can ask for your review.');
    btn.disabled=true;btn.textContent='Saving...';let res=null;
    try{res=await kpSend('submit_lead',{p_name:n,p_phone:ph,p_email:em,p_area:val('area'),p_lover:one('lover'),p_tea_style:one('milk'),p_knows:one('know'),p_wants:on('next').map(x=>x.dataset.v),p_source:src,p_consent:true})}catch{}
    btn.disabled=false;btn.textContent='Get my sample pass';const saved=res?.status==='ok',again=res?.status==='already',pre=window.KP_PREVIEW;
    $('#who').textContent=again?'Welcome back, '+n:'Sample pass for '+n;$('#code').textContent=saved?res.code:again?'Already in':pre?'Preview':'Almost done';
    $('#step').textContent=saved?'You are done. Show this screen to collect your pouch.':again?'This number has already signed up. Show this screen if you have not had your pouch yet.':pre?'This is a preview, so nothing was saved. On the live website, a pass code shows here.':'Your details did not save. Send them on WhatsApp instead, then show the sent message to collect your pouch.';
    $('#wa').hidden=$('#help').hidden=!!res||!!pre;
    $('#wa').href=wa(['Kalimpahar free tea sample','Name: '+n,'Phone: '+ph,em&&'Email: '+em,val('area')&&'Area: '+val('area'),'Chai or coffee: '+txt('lover'),'Drinks tea: '+txt('milk'),'Heard of Kalimpong: '+txt('know'),txt('next')&&'Wants to try: '+txt('next')].filter(Boolean).join('\n'));
    f.hidden=true;done.hidden=false;done.focus();done.scrollIntoView({block:'center'})});
  $('#again').addEventListener('click',()=>{f.reset();done.hidden=true;f.hidden=false;$('#name').focus()});
}
/* pre-booking form */
const pb=$('#pb');if(pb){
  const q=new URLSearchParams(location.search),packs={},rows=$$('.pbr',pb),val=i=>$('#'+i).value.trim(),nm=id=>by(id)?.name||id;
  const set=(r,n)=>{n=Math.max(0,Math.min(10,n));if(n)packs[r.dataset.id]=n;else delete packs[r.dataset.id];$('.qty span',r).textContent=n;r.classList.toggle('on',n>0)};
  rows.forEach(r=>r.addEventListener('click',e=>{const b=e.target.closest('[data-n]');if(b){$('#bErr').hidden=true;set(r,(packs[r.dataset.id]||0)+ +b.dataset.n)}}));
  const first=rows.find(r=>r.dataset.id===q.get('p'));if(first)set(first,1);
  const fail=(e,m)=>{$('#bErr').textContent=m;$('#bErr').hidden=false;e?.focus()},btn=$('button[type=submit]',pb);
  pb.addEventListener('submit',async e=>{
    e.preventDefault();$('#bErr').hidden=true;const n=val('bName'),ph=phone(val('bPhone')),pin=val('bPin').replace(/\s/g,''),what=Object.entries(packs).map(([k,v])=>v+' x '+nm(k)).join(', ');
    if(!what)return fail(rows[0]&&$('[data-n="1"]',rows[0]),'Please add at least one product. Press + beside it.');if(!n)return fail($('#bName'),'Please enter your name.');if(!good(ph))return fail($('#bPhone'),'Please enter a 10-digit mobile number.');if(!/^[1-9]\d{5}$/.test(pin))return fail($('#bPin'),'Please enter a 6-digit PIN code.');if(!$('#bOk').checked)return fail($('#bOk'),'Please tick the box so we can message you.');
    btn.disabled=true;btn.textContent='Saving...';let ok=false,from='';try{from=q.get('s')||sessionStorage.getItem('kp-from')||''}catch{}
    try{ok=(await kpSend('submit_prebooking',{p_name:n,p_phone:ph,p_pincode:pin,p_items:packs,p_source:from.slice(0,40),p_consent:true})).status==='ok'}catch{}
    btn.disabled=false;btn.textContent='Pre-book now';const pre=window.KP_PREVIEW;
    $('#bWho').textContent=ok?'Thank you, '+n:n;$('#bHead').textContent=ok?'You are in':pre?'Preview':'Almost done';$('#bWhat').textContent=what;
    $('#bStep').textContent=ok?'Nothing to pay now. We will send the price and your pre-booking offer on WhatsApp before we open, and then you decide.':pre?'This is a preview, so nothing was saved.':'That did not save. Please send it on WhatsApp instead.';
    $('#bWa').hidden=ok||!!pre;$('#bWa').href=wa(`Hello Kalimpahar, I want to pre-book:\n${what}\nName: ${n}\nPhone: ${ph}\nPIN code: ${pin}`);
    const d=$('#bDone');pb.hidden=true;d.hidden=false;d.focus();d.scrollIntoView({block:'center'})});
  $('#bAgain').addEventListener('click',()=>{$('#bDone').hidden=true;pb.hidden=false;pb.scrollIntoView()});
}
/* review form */
const rf=$('#rf');if(rf){
  const val=i=>$('#'+i).value.trim(),btn=$('button[type=submit]',rf),pick=n=>$(`[name=${n}]:checked`,rf)?.value,fail=(i,m)=>{$('#rErr').textContent=m;$('#rErr').hidden=false;$('#'+i)?.focus()},want=new URLSearchParams(location.search).get('p');
  if(want&&[...$('#rWhat').options].some(o=>o.value===want))$('#rWhat').value=want;
  rf.addEventListener('submit',async e=>{
    e.preventDefault();$('#rErr').hidden=true;const n=val('rName'),ph=phone(val('rPhone')),star=+pick('rStar')||0,buy=pick('rBuy'),what=$('#rWhat').selectedOptions[0]?.textContent||'';
    if(!star)return fail('rStar5','Please choose a score.');if(val('rText').length<3)return fail('rText','Please write a few words.');if(!n)return fail('rName','Please enter your name.');if(!good(ph))return fail('rPhone','Please enter a 10-digit mobile number.');if(!$('#rOk').checked)return fail('rOk','Please tick the last box so we can keep your review.');
    btn.disabled=true;btn.textContent='Sending...';let ok=false;
    try{ok=(await kpSend('submit_review',{p_name:n,p_phone:ph,p_product:val('rWhat'),p_rating:star,p_would_buy:buy?buy==='yes':null,p_comment:val('rText'),p_hide_name:!$('#rFirst').checked,p_show:$('#rShow').checked,p_consent:true})).status==='ok'}catch{}
    btn.disabled=false;btn.textContent='Send my review';if(!ok&&!window.KP_PREVIEW)return fail('','That did not save. Please try again in a minute.');
    $('#rStep').textContent=$('#rShow').checked?'We will match it to your sample or order, and then it goes on this page. It can take a day or two.':'Only Kalimpahar will read it. It will not go on the website.';
    $('#rWa').href=wa(`Hello Kalimpahar, here is my photo of ${what}. You may show it with my review.`);rf.hidden=true;$('#rDone').hidden=false;$('#rDone').focus()});
}
/* homestay page: choose a stay, send dates */
const sf=$('#sf');if(sf){
  const q=new URLSearchParams(location.search),val=i=>$('#'+i).value.trim(),ist=n=>new Date(Date.now()+198e5+n*864e5).toISOString().slice(0,10),nice=d=>new Date(d+'T00:00:00Z').toLocaleDateString('en-IN',{weekday:'short',day:'numeric',month:'long',timeZone:'UTC'}),btn=$('button[type=submit]',sf),many=(n,a)=>n+' '+a+(n===1?'':'s');
  let L=window.STAYS||[];const pick=()=>L.find(y=>y.id===val('sStay')),whole=i=>/^\d{1,3}$/.test(val(i))?+val(i):0;
  $('#sIn').min=ist(0);$('#sIn').max=ist(365);
  const cost=()=>{const y=pick(),n=whole('sNights'),g=whole('sGuests'),c=$('#sCost');c.hidden=!(y&&n&&g);if(!c.hidden)c.textContent=y.max_guests&&g>y.max_guests?`${y.name} has room for ${y.max_guests} guests.`:`About ${rs(y.price_pp*n*g)} for ${many(g,'guest')} and ${many(n,'night')}. You pay ${y.name} directly.`};
  const choose=id=>{if(L.some(y=>y.id===id)){$('#sStay').value=id;cost()}};
  window.kpStays=l=>{l=l.filter(y=>L.some(x=>x.id===y.id));L=l;const was=val('sStay'),view=$('#stayview'),box=$('#stays')||view;if(view){const y=l.find(x=>x.id===view.dataset.id);if(y){view.innerHTML=K.stayPage(y);$('#sStay').innerHTML=K.stayOptions(l);return choose(was)}l=[]}if(!l.length){box.innerHTML=view?'<section class="sec wrap"><h1>This homestay is not taking guests right now</h1><p class="lead" style="margin:16px 0 26px">Please look again soon.</p><a class="btn" href="/stays">See all homestays</a></section>':'<p class="lead" style="padding-block:20px 60px">No homestays are open for booking right now. Please look again soon.</p>';$('#ask').hidden=true;return}$('#ask').hidden=false;box.innerHTML=l.map(K.stayCard).join('');$('#sStay').innerHTML=K.stayOptions(l);choose(was)};
  sf.addEventListener('input',()=>{$('#sErr').hidden=true;cost()});D.addEventListener('click',e=>{const a=e.target.closest('[data-stay]');if(a)choose(a.dataset.stay)});
  choose($('#stayview')?.dataset.id||q.get('stay')||location.hash.slice(1)||(L.length===1?L[0].id:''));
  const fail=(i,m)=>{$('#sErr').textContent=m;$('#sErr').hidden=false;$('#'+i).focus()};
  sf.addEventListener('submit',async e=>{
    e.preventDefault();$('#sErr').hidden=true;const y=pick(),d=val('sIn'),n=whole('sNights'),g=whole('sGuests'),nm=val('sName'),ph=phone(val('sPhone')),msg=val('sMsg');
    if(!y)return fail('sStay','Please choose a homestay.');if(!d||d<ist(0)||d>ist(365))return fail('sIn','Please choose the day you arrive, within the next year.');if(n<1||n>30)return fail('sNights','Please enter 1 to 30 nights.');if(g<1)return fail('sGuests','How many guests are coming?');if(y.max_guests&&g>y.max_guests)return fail('sGuests',`${y.name} has room for ${y.max_guests} guests. For a bigger group, message us on WhatsApp.`);if(!nm)return fail('sName','Please enter your name.');if(!good(ph))return fail('sPhone','Please enter a 10-digit Indian mobile number.');if(!$('#sOk').checked)return fail('sOk','Please tick the box so we can ask the homestay for you.');
    btn.disabled=true;btn.textContent='Sending...';let r=null,from='';try{from=q.get('s')||sessionStorage.getItem('kp-from')||''}catch{}
    try{r=await kpSend('submit_stay_request',{p_stay:y.id,p_name:nm,p_phone:ph,p_check_in:d,p_nights:n,p_guests:g,p_message:msg,p_source:from.slice(0,40),p_consent:true})}catch{}
    btn.disabled=false;btn.textContent='Send my request';if(r?.status==='closed')return fail('sStay',`${y.name} is not taking requests right now. Please choose another homestay.`);if(r?.status==='full')return fail('sGuests',`${y.name} has room for ${r.max} guests.`);
    const ok=r?.status==='ok',pre=window.KP_PREVIEW,what=`${y.name}, ${nice(d)}, ${many(n,'night')}, ${many(g,'guest')}`;
    $('#sWho').textContent=ok?'Request sent, '+nm:nm;$('#sCode').textContent=ok?r.code:pre?'Preview':'Almost done';$('#sWhat').textContent=what;
    $('#sStep').textContent=ok?'We will ask the homestay and message you on WhatsApp. Nothing is booked until then, so please wait before you buy tickets.':pre?'This is a preview, so nothing was saved.':'That did not save. Please send it on WhatsApp instead.';
    $('#sWa').hidden=ok||!!pre;$('#sWa').href=wa(`Hello Kalimpahar, I would like to stay at ${what}.\nName: ${nm}\nPhone: ${ph}${msg?'\n'+msg:''}`);
    const x=$('#sDone');sf.hidden=true;x.hidden=false;x.focus();x.scrollIntoView({block:'center'})});
  $('#sAgain').addEventListener('click',()=>{$('#sDone').hidden=true;sf.hidden=false;($('#stays')||$('#stayview')).scrollIntoView()});
}
/* viewpoints: the filters also live in the address, so /viewpoints?month=1&area=gangtok can be sent to a friend or put under a post */
const vf=$('#vf');if(vf){
  const F={area:$('#vArea'),month:$('#vMonth'),kind:$('#vKind'),q:$('#vText')},free=$('#vFree'),cardsV=$$('#vg .vc'),q=new URLSearchParams(location.search);
  for(const[k,e]of Object.entries(F)){const v=q.get(k);if(v&&(e.tagName!=='SELECT'||[...e.options].some(o=>o.value===v)))e.value=v}free.checked=q.get('permit')==='no';
  const run=push=>{let n=0;const a=F.area.value,t=F.q.value.trim().toLowerCase();
    for(const c of cardsV){const d=c.dataset,ok=(!a||(a.startsWith('state:')?d.state===a.slice(6):d.area===a))&&(!F.month.value||d.months.split(' ').includes(F.month.value))&&(!F.kind.value||d.kinds.split(' ').includes(F.kind.value))&&(!t||t.split(/\s+/).every(w=>d.q.includes(w)))&&(!free.checked||!('permit'in d));c.hidden=!ok;n+=ok}
    $('#vn').textContent=n+(n===1?' viewpoint':' viewpoints')+(F.month.value?', good in '+F.month.selectedOptions[0].textContent:'');$('#v0').hidden=n>0;$('#v0t').textContent=/^[6-9]$/.test(F.month.value)?'These are the monsoon months. Cloud hides most views, and rain can close hill roads. October is the next good month.':'Try another month or area.';
    if(push){const u=new URLSearchParams(location.search);for(const[k,e]of Object.entries(F))e.value.trim()?u.set(k,e.value.trim()):u.delete(k);free.checked?u.set('permit','no'):u.delete('permit');try{history.replaceState(null,'',location.pathname+(u.size?'?'+u:''))}catch{}}};
  vf.addEventListener('input',()=>run(true));D.addEventListener('click',e=>{if(e.target.closest('[data-vclear]')){vf.reset();run(true);F.area.focus()}});run(false)}
D.addEventListener('click',e=>{const b=e.target.closest('[data-showmap]');if(!b)return;const m=b.closest('[data-map]'),f=el('iframe');f.src='https://www.google.com/maps?q='+m.dataset.map+'&z=12&output=embed';f.title='Google map';f.loading='lazy';f.referrerPolicy='no-referrer-when-downgrade';f.allowFullscreen=true;m.replaceChildren(f);f.focus()});
paint();

/* movement: things below the first screen arrive as you reach them, and the hills move slower than the page */
(()=>{
  const head=$('.head'),par=$$('[data-par]'),still=calm.matches;
  let due=false;const move=()=>{due=false;const y=scrollY;head?.classList.toggle('stuck',y>40);if(still||calm.matches)return;
    for(const e of par){const s=e.closest('section'),r=s.getBoundingClientRect();if(r.bottom<0||r.top>innerHeight)continue;const k=+e.dataset.par;
      // hills: the far ridge follows the page most. Pictures: they slide inside their frame, never past its edge
      if(e.tagName==='g')e.style.transform=`translateY(${(Math.max(0,-r.top)*(.55-k)*.5).toFixed(1)}px)`;
      else{const p=Math.max(-1,Math.min(1,(r.top+r.height/2-innerHeight/2)/(innerHeight/2+r.height/2)));e.style.transform=`translateY(${(-p*r.height*.11).toFixed(1)}px)`}}};
  addEventListener('scroll',()=>{if(!due){due=true;requestAnimationFrame(move)}},{passive:true});move();
  if(still||!('IntersectionObserver'in window))return;
  const io=new IntersectionObserver(l=>{for(const x of l)if(x.isIntersecting){const e=x.target;io.unobserve(e);e.classList.add('seen');requestAnimationFrame(()=>{const d=parseFloat(e.style.getPropertyValue('--d'))||0;e.removeAttribute('data-in');setTimeout(()=>{e.classList.remove('seen');e.style.removeProperty('--d')},1500+d*1000)})}},{rootMargin:'0px 0px -8% 0px'});
  const add=(q,kind='up',step=.08)=>{const n=new Map();$$(q).forEach(e=>{const i=n.get(e.parentElement)||0;n.set(e.parentElement,i+1);if(e.hidden||e.getBoundingClientRect().top<innerHeight*.92)return;e.dataset.in=kind;if(i)e.style.setProperty('--d',(i%4*step).toFixed(2)+'s');io.observe(e)})};
  add('.cat','sun',.12);add('.dalle img','roll');
  add('main .card,main .top,.dalle .wrap>div>*,.brew>*,.taste .wrap>*,.duo>*,.places li,.how li,.rvs>li,.nts>*,.split details,.stay,.part .tx,.try');
  // phones have no hover, so the sun comes up behind a pack while it is in the middle of the screen
  if(matchMedia('(hover:none)').matches){const lit=new IntersectionObserver(l=>l.forEach(x=>x.target.classList.toggle('lit',x.isIntersecting)),{rootMargin:'-22% 0px -22% 0px'});const watch=()=>$$('.card .pic').forEach(e=>lit.observe(e));watch();for(const b of ['#all','#first'])if($(b))new MutationObserver(watch).observe($(b),{childList:true})}
})();

/* the small bar at the bottom. It asks for the real count, stays closed once closed, and is left out where it would be in the way */
(async()=>{const b=$('#bar');if(!b||/^\/(prebook|sample|reviews|privacy|stays?|viewpoints)\b/.test(location.pathname))return;try{if(sessionStorage.getItem('kp-bar'))return}catch{}
  let c=null;try{c=await kpSend('public_count',{})}catch{}
  $('#barText').textContent=K.barText(S,c);if(c?.what==='orders'){$('#barGo').textContent='See the shop';$('#barGo').href='/shop'}
  b.hidden=false;D.body.classList.add('hasbar');$('#barX').onclick=()=>{b.hidden=true;D.body.classList.remove('hasbar');try{sessionStorage.setItem('kp-bar','1')}catch{}}})();

/* the page already holds the products from the last upload. This brings in anything changed in the dashboard since then. */
const here=location.pathname.match(/^\/products\/([a-z0-9-]+)\/?$/)?.[1];
function refresh(products,settings){
  const old=JSON.stringify([P,S]);P=K.visible(products);S=settings;if(JSON.stringify([P,S])===old&&!$('#finding'))return;
  const all=$('#all'),first=$('#first'),chips=$('#chips'),was=$('#chips [aria-pressed=true]')?.dataset.cat||'all';
  if(all){all.innerHTML=K.cards(P,2);chips.innerHTML=K.chips(P);filter($(`#chips [data-cat="${was}"]`)?was:'all')}
  if(first)first.innerHTML=K.cards(P.slice(0,4));
  if(here){const p=by(here),m=$('#main');if(p){m.innerHTML=K.item(p,P,S);const h=K.itemHead(p,S);D.title=h.title;$('link[rel=canonical]').href=h.url;$('meta[name=description]').content=h.desc;$('meta[name=robots]')?.remove();$$('script[type="application/ld+json"]').forEach(x=>x.remove());D.head.insertAdjacentHTML('beforeend',h.ld)}
    else m.innerHTML='<section class="sec wrap"><h1>This product is not here</h1><p class="lead" style="margin:16px 0 26px">It may have moved, or we may have stopped selling it.</p><a class="btn" href="/shop">See the shop</a></section>'}
  links();paint()}
async function latest(){
  if(window.KP_PREVIEW||!C.url)return;
  try{const c=JSON.parse(sessionStorage.getItem('kp-live'));if(c&&Date.now()-c.t<12e4)return refresh(c.p,c.s)}catch{}
  const get=async q=>{const r=await fetch(C.url.replace(/\/$/,'')+'/rest/v1/'+q,{headers:{apikey:C.key},signal:AbortSignal.timeout(12000)});if(!r.ok)throw Error(r.status);return r.json()};
  try{const[p,s]=await Promise.all([get('products?select='+K.FIELDS+'&order=sort'),get('settings?select=key,value')]),o=Object.fromEntries(s.map(x=>[x.key,x.value]));
    for(const x of p)for(const k of['price','mrp'])if(x[k]!=null)x[k]=Number(x[k]);
    try{sessionStorage.setItem('kp-live',JSON.stringify({t:Date.now(),p,s:o}))}catch{}refresh(p,o)}
  catch{if($('#finding'))$('#finding').innerHTML='<h1>We could not load this product</h1><p class="lead" style="margin:16px 0 26px">Check your connection and try again.</p><a class="btn" href="/shop">See the shop</a>'}}
latest();
if(sf&&!window.KP_PREVIEW&&C.url)fetch(C.url.replace(/\/$/,'')+'/rest/v1/stays?select='+K.STAY+'&order=sort,name',{headers:{apikey:C.key},signal:AbortSignal.timeout(12000)}).then(r=>r.ok?r.json():null).then(l=>{if(l&&JSON.stringify(l.map(y=>[y.id,y.updated_at]))!==JSON.stringify((window.STAYS||[]).map(y=>[y.id,y.updated_at])))kpStays(l)}).catch(()=>{});

/* one anonymous visit count: page, where the visitor came from, new or not. Nothing about the person. */
(()=>{
  if(window.KP_PREVIEW||!C.url||navigator.webdriver&&!window.KP_TEST)return;let mine=false,fresh=true;try{mine=!!localStorage.getItem('kp-owner');fresh=!sessionStorage.getItem('kp-seen');sessionStorage.setItem('kp-seen','1')}catch{}if(mine)return;
  const q=new URLSearchParams(location.search),host=(()=>{try{return new URL(D.referrer).hostname.replace(/^www\./,'')}catch{return''}})();
  const names=[[/(^|\.)google\./,'google'],[/bing\.com$/,'bing'],[/duckduckgo/,'duckduckgo'],[/chatgpt\.com$|openai\.com$/,'chatgpt'],[/claude\.ai$/,'claude'],[/gemini\.google/,'gemini'],[/perplexity\.ai$/,'perplexity'],[/copilot\./,'copilot'],[/instagram\.com$/,'instagram'],[/facebook\.com$/,'facebook'],[/whatsapp\.com$|wa\.me$/,'whatsapp'],[/youtube\.com$/,'youtube']];
  const tag=(q.get('s')||q.get('utm_source')||'').toLowerCase().replace(/^www\.|\.(com|ai)$/g,'').slice(0,30),known=host&&(names.filter(n=>n[0].test(host)).pop()?.[1]||host.slice(0,30));
  let from=tag||(host&&host!==location.hostname?known:'direct');try{if(fresh)sessionStorage.setItem('kp-from',from);else from=sessionStorage.getItem('kp-from')||from}catch{}
  fetch(C.url.replace(/\/$/,'')+'/rest/v1/rpc/track_view',{method:'POST',keepalive:true,headers:{apikey:C.key,'Content-Type':'application/json'},body:JSON.stringify({p_path:location.pathname.replace(/\.html$/,'').replace(/(.)\/$/,'$1').toLowerCase(),p_source:from,p_new:fresh})}).catch(()=>{})})();
}
