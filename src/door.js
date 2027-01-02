/* Logging in and signing up at admin.kalimpahar.com: login.html and signup.html.
   Naveen and his team go on to /dashboard, homestay owners to /homestay. Each side keeps its own log-in in the browser (kp-team and kp-homestay), so they never mix.
   An owner logs in with their WhatsApp number, or with their email if they gave one. At Supabase their account is made from the number, so an email is looked up by the homestay function. */
{
const C=window.KALIMPAHAR||{},D=document,$=(s,e=D)=>e.querySelector(s),form=$('#f'),up=D.body.dataset.page==='signup';
const digits=v=>v.replace(/\D/g,'').replace(/^(?:0|91)(?=\d{10}$)/,''),good=p=>/^[6-9]\d{9}$/.test(p),isMail=v=>/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(v),OURS='@homestays.kalimpahar.com';
const keep=(k,v)=>{try{sessionStorage.setItem(k,v)}catch{}},kept=k=>{try{const v=sessionStorage.getItem(k);sessionStorage.removeItem(k);return v}catch{return null}};
const no=(m,i)=>{const e=$('#err');e.textContent=m;e.hidden=false;if(i)$('#'+i).focus()};
/* what went wrong, in plain words. When nothing came back, a look at our own page tells whose side it is */
const why=async(e,wrong)=>{const m=String(e?.message||e),s=e?.status,ours='Our side is not answering. Try again in a few minutes.';
  if(navigator.onLine===false||!(s>=400)&&/fetch|network|load failed|timed? ?out|aborted/i.test(m))return navigator.onLine!==false&&await fetch('/robots.txt?'+Date.now(),{cache:'no-store'}).then(r=>r.ok,()=>false)?ours:'We could not connect. Check your internet and try again.';
  return s===429||/rate limit|too many/i.test(m)?'Too many tries. Wait a few minutes, then try again.':s>=500?ours:s>=400&&wrong||m||'That did not work. Try again.'};
const client=key=>{if(!window.supabase||!C.url)throw Error('Part of this page did not open. Refresh it, then try again.');return supabase.createClient(C.url,C.key,{auth:{storageKey:key,detectSessionInUrl:false}})};
async function ask(b){const r=await fetch(C.url+'/functions/v1/homestay',{method:'POST',signal:AbortSignal.timeout?.(30000),headers:{apikey:C.key,'content-type':'application/json'},body:JSON.stringify(b)}),j=await r.json().catch(()=>({}));if(!r.ok)throw Object.assign(Error(j.error||''),{status:r.status});return j}

/* who is it? A number is always a homestay owner. An email is Naveen or his team first, and then an owner */
async function enter(id,password){
  const mine=id.replace(OURS,'');
  if(!mine.includes('@')){const r=await client('kp-homestay').auth.signInWithPassword({email:digits(mine)+OURS,password});if(r.error)throw r.error;return'home'}
  const email=id.toLowerCase(),r=await client('kp-team').auth.signInWithPassword({email,password});
  if(!r.error)return'team';if(!(r.error.status>=400&&r.error.status<429))throw r.error;
  const s=await ask({action:'login',email,password}),x=await client('kp-homestay').auth.setSession(s);if(x.error)throw x.error;return'home'}
const open=k=>{const n=kept('kp-next')||'';try{localStorage.setItem('kp-in',k)}catch{}location.replace(k==='team'?'/dashboard'+(/^#[a-z]{3,12}(\/[\w:-]{1,60})?$/.test(n)?n:''):'/homestay')};
/* one job at a time: the button waits, then the dashboard opens or the reason shows */
async function work(doing,job,wrong){
  const b=$('#go'),t=b.textContent;$('#err').hidden=true;if($('#say'))$('#say').hidden=true;
  try{localStorage.setItem('kp-try','1');localStorage.removeItem('kp-try')}catch{return no('This browser does not let the page remember you. Allow cookies for it, or open it in Chrome or Safari.')}
  b.disabled=true;b.textContent=doing;
  try{const k=await job();b.textContent='Opening your dashboard...';open(k)}catch(e){console.error(e);const m=await why(e,wrong);b.disabled=false;b.textContent=t;no(m)}}
const eye=()=>{const e=$('#eye'),p=$('#pass');e.onclick=()=>{const on=p.type==='password';p.type=on?'text':'password';e.setAttribute('aria-pressed',on);p.focus()}};
const weak=w=>w.length<8?'The password needs at least 8 letters or numbers.':'';

/* ---------- log in ---------- */
function login(){
  const m=(kept('kp-door')||'').trim();if(m){$('#say').textContent=m;$('#say').hidden=false}
  form.onsubmit=e=>{e.preventDefault();const id=$('#who').value.trim(),w=$('#pass').value,at=id.includes('@');
    if(!id)return no('Write your email or WhatsApp number.','who');if(at?!isMail(id):!good(digits(id)))return no(at?'Check the email address.':'Write your email, or your 10-digit WhatsApp number.','who');if(!w)return no('Write your password.','pass');
    work('Logging in...',()=>enter(id,w),`That ${at?'email':'number'} and password do not match.`)}}

/* ---------- sign up, for homestay owners ---------- */
function signup(){let made='';
  form.onsubmit=e=>{e.preventDefault();const name=$('#name').value.trim(),phone=digits($('#phone').value),email=$('#mail').value.trim().toLowerCase(),password=$('#pass').value;
    if(name.length<2)return no('Write your name.','name');if(!good(phone))return no('Write your 10-digit WhatsApp number.','phone');if(email&&!isMail(email))return no('Check the email address, or leave it empty.','mail');if(weak(password))return no(weak(password),'pass');if(!$('#ok').checked)return no('Tick the box so that we can message you.','ok');
    work('Making your account...',async()=>{if(made!==phone){await ask({action:'join',name,phone,email,password,website:$('#web').value});made=phone}return enter(phone,password)})}}

/* ---------- a private link that Naveen sends. It works once, and the owner chooses a password ---------- */
const LINK=location.hash.match(/^#join=([\w-]{20,200})$/),logo=$('.logo').outerHTML,look=$('#eye').outerHTML;if(location.hash)history.replaceState(null,'',location.pathname+location.search);
async function invited(sure){
  let team;try{team=localStorage.getItem('kp-team')}catch{}
  if(team&&!sure){/* Naveen or his team pressed it by mistake. It would not work for the owner after that */
    form.innerHTML=logo+'<h1>This link is for a homestay owner</h1><p>It works only once, so send it to them and do not open it here.</p><button class="btn">Go to my dashboard</button><button class="btn line" type="button" id="any">Open it anyway</button>';
    form.onsubmit=e=>{e.preventDefault();location.replace('/dashboard')};$('#any').onclick=()=>invited(1);return}
  D.title='Choose your password | Kalimpahar';form.onsubmit=e=>e.preventDefault();form.innerHTML=logo+'<h1>Opening your link</h1><div class="run" role="status" aria-label="Please wait"><i></i></div>';
  try{const sb=client('kp-homestay');await sb.auth.signOut({scope:'local'});const r=await sb.auth.verifyOtp({type:'recovery',token_hash:LINK[1]});if(r.error)throw r.error;
    choose(sb,r.data.user.email.replace(OURS,''),(await sb.rpc('owner_email')).data||'')}
  catch(e){const m=await why(e,'gone');if(m==='gone'){keep('kp-door','That link has ended or was already used. Ask us for a new one on WhatsApp.');return location.replace('/login')}
    form.innerHTML=logo+'<h1>The link did not open</h1><p id="err" class="err" role="alert"></p><button class="btn" id="go">Try again</button>';no(m);form.onsubmit=e=>{e.preventDefault();invited(1)}}}
function choose(sb,phone,mail){let saved='';
  form.innerHTML=logo+`<h1>Choose your password</h1><label>WhatsApp number<input name="username" autocomplete="username" readonly></label><label>Email <small>optional</small><input id="mail" type="email" inputmode="email" autocomplete="email" autocapitalize="none" spellcheck="false" maxlength="254"></label><div class="pw"><label>New password <small>at least 8 letters or numbers</small><input id="pass" type="password" autocomplete="new-password" maxlength="72"></label>${look}</div><p id="err" class="err" role="alert" hidden></p><button class="btn" id="go">Save and open</button>`;
  $('[readonly]').value=phone;$('#mail').value=mail;eye();
  form.onsubmit=e=>{e.preventDefault();const email=$('#mail').value.trim().toLowerCase(),password=$('#pass').value;
    if(email&&!isMail(email))return no('Check the email address, or leave it empty.','mail');if(weak(password))return no(weak(password),'pass');
    work('Saving...',async()=>{
      if(saved!==password){const r=await sb.auth.updateUser({password});if(r.error)throw /weak|leaked|pwned|contain/i.test(r.error.message)?Error('That password is too easy to guess. Choose another one.'):/different/i.test(r.error.message)?Error('That is your old password. Choose a new one.'):r.error;saved=password}
      if(email!==mail){const r=await sb.rpc('owner_email',{p_email:email});if(r.error&&r.error.code!=='PGRST202')throw r.error;mail=email}return'home'})}}

/* ---------- start ---------- */
if(LINK)invited();
else{
  (up?signup:login)();eye();
  /* what was typed comes along to the other page */
  const was=kept('kp-who'),to=up?was?.includes('@')?'#mail':'#phone':'#who';if(was)$(to).value=was;
  $('.alt a').addEventListener('click',()=>{const v=(up?$('#phone').value||$('#mail').value:$('#who').value).trim();if(v)keep('kp-who',v)});
  if(matchMedia('(hover:hover)').matches)(was?$('#pass'):$('form input')).focus()}
}
