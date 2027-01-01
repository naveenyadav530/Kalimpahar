// Netlify or Cloudflare runs this on every push and every "Publish". It reads the products from Supabase and writes the finished website to dist/.
import fs from 'node:fs';import path from 'node:path';import vm from 'node:vm';import {pathToFileURL,fileURLToPath} from 'node:url';
const here=path.dirname(fileURLToPath(import.meta.url)),from=here+'/site',to=here+'/dist';
const box={};box.window=box;vm.runInNewContext(fs.readFileSync(from+'/config.js','utf8'),box);const {url,key}=box.KALIMPAHAR;
await import(pathToFileURL(from+'/render.js'));

async function data(){
  if(process.env.SITE_DATA)return JSON.parse(fs.readFileSync(process.env.SITE_DATA,'utf8'));
  let last;for(let i=0;i<4;i++){try{const r=await fetch(url+'/rest/v1/rpc/site_data',{method:'POST',headers:{apikey:key,'Content-Type':'application/json'},body:'{}',signal:AbortSignal.timeout(20000)});if(r.ok)return await r.json();last=r.status+' '+(await r.text()).slice(0,200)}catch(e){last=e.message}await new Promise(z=>setTimeout(z,5000*(i+1)))}
  // stopping here is safe: Netlify keeps the old website online
  throw Error('Could not read the products from Supabase: '+last)}

/* Viewpoint photos. src/views.json names a file on Wikimedia Commons. Here we ask Commons who took it and under which licence, keep only free ones, and copy the photo to our own site.
   Anything that goes wrong only means a photo from close by, with its name, instead of its own. It never stops the website from being published. */
const FREE=/^(cc0|cc[ -]by(-sa)?[ -]\d|public domain|pd\b|attribution$)/i,UA={'User-Agent':'Kalimpahar website build (https://kalimpahar.com)'};
const plain=h=>String(h||'').replace(/<[^>]*>/g,'').replace(/&amp;/g,'&').replace(/&(quot|#0?39|lt|gt|nbsp);/g,m=>({'&quot;':'"','&lt;':'','&gt;':'','&nbsp;':' '}[m]||"'")).replace(/\s+/g,' ').trim().slice(0,90);
async function photos(views){
  const api=process.env.COMMONS_API||'https://commons.wikimedia.org/w/api.php',want=views.places.filter(v=>v.photo),end=Date.now()+120000,https=u=>/^https?:\/\//.test(u||'')?u:'';
  const ask=async u=>{for(let i=0;i<3&&Date.now()<end;i++){try{const r=await fetch(u,{headers:UA,signal:AbortSignal.timeout(20000)});if(r.ok)return r;if(r.status!==429&&r.status<500)return null}catch{}await new Promise(z=>setTimeout(z,2000*(i+1)))}return null};
  const info={};for(let i=0;i<want.length;i+=25){const r=await ask(api+'?'+new URLSearchParams({action:'query',format:'json',formatversion:'2',redirects:'1',prop:'imageinfo',iiprop:'url|mime|extmetadata',iiurlwidth:'1280',titles:want.slice(i,i+25).map(v=>'File:'+v.photo).join('|')}));if(!r)continue;
    const q=(await r.json()).query||{},name={};for(const n of[...(q.normalized||[]),...(q.redirects||[])])name[n.from]=n.to;const end1=t=>{for(let k=0;k<3&&name[t];k++)t=name[t];return t};
    for(const v of want.slice(i,i+25)){const p=(q.pages||[]).find(p=>p.title===end1('File:'+v.photo));if(p?.imageinfo)info[v.id]=p.imageinfo[0]}}
  let n=0;const no=[];fs.mkdirSync(to+'/img/views',{recursive:true});
  const one=async v=>{try{const f=info[v.id],m=f?.extmetadata||{},licence=plain(m.LicenseShortName?.value);if(!f||!FREE.test(licence)||/\b(nc|nd)\b/i.test(licence)||!['image/jpeg','image/png'].includes(f.mime))return no.push(v.id+' ('+(licence||'not found')+')');
    const r=await ask(f.thumburl||f.url),type=r?.headers.get('content-type')||'';if(!r||!/^image\/(jpeg|png)/.test(type))return no.push(v.id+' (no picture)');const b=Buffer.from(await r.arrayBuffer());if(b.length<5000||b.length>4e6)return no.push(v.id+' (size)');
    const file=v.id+(type.includes('png')?'.png':'.jpg');fs.writeFileSync(to+'/img/views/'+file,b);v.pic='/img/views/'+file;v.by={name:plain(m.Artist?.value)||'Unknown',licence,licence_url:https(m.LicenseUrl?.value),page:https(f.descriptionurl)||'https://commons.wikimedia.org/'};n++}catch(e){no.push(v.id+' ('+e.message+')')}};
  const line=[...want];await Promise.all([1,2,3].map(async()=>{while(line.length&&Date.now()<end)await one(line.shift())}));
  console.log(`Viewpoint photos: ${n} of ${want.length}.`+(no.length?' Without: '+no.join(', '):''))}

fs.rmSync(to,{recursive:true,force:true}); // start clean, so that an inactive homestay never stays behind from an older build
const d=await data(),kit=JSON.parse(fs.readFileSync(from+'/kit.json','utf8'));
if(kit.views)try{await photos(kit.views)}catch(e){console.log('No viewpoint photos this time: '+e.message)}
const pages=globalThis.KP.site(kit,d.products,d.settings,d.prints,new Date().toISOString(),d.stays||[],d.stay_prints||{},d.reviews||[],d.notes||[]);
fs.cpSync(from,to,{recursive:true});
// Cloudflare refuses rules with a full address, and would use the general product page even where a product has its own. src/cloudflare.js does that part there.
if(process.env.NETLIFY!=='true')pages._redirects=pages._redirects.split('\n').filter(l=>l.startsWith('/')&&!l.startsWith('/products/*')).join('\n')+'\n';
for(const [f,t] of Object.entries(pages)){fs.mkdirSync(path.dirname(to+'/'+f),{recursive:true});fs.writeFileSync(to+'/'+f,t)}

// refuse to publish something broken
const bad=[];if(!d.products.length)bad.push('no products');
for(const [f,t] of Object.entries(pages))if(f.endsWith('.html')){if(!t.includes('<h1'))bad.push(f+' has no heading');if(/\[\[\w+\]\]/.test(t))bad.push(f+' has an unfilled gap')}
for(const p of d.products)if(p.status==='live'&&!pages['products/'+p.id+'.html'].includes('"price": "'+Number(p.price).toFixed(2)+'"'))bad.push(p.id+' has no price');
if(!(d.stays||[]).length&&(Object.keys(pages).some(f=>/^stay/.test(f))||pages['sitemap.xml'].includes('/stays<')||pages['index.html'].includes('href="/stays')))bad.push('the homestay page is switched off but would show');
if(bad.length)throw Error('Not published: '+bad.join(', '));
console.log(`Built ${Object.keys(pages).length} files with ${d.products.length} products.`);
