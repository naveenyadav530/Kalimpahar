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

const d=await data(),kit=JSON.parse(fs.readFileSync(from+'/kit.json','utf8')),pages=globalThis.KP.site(kit,d.products,d.settings,d.prints,new Date().toISOString(),d.stays||[],d.stay_prints||{},d.reviews||[],d.notes||[]);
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
