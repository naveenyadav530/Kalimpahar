// The hill village: a small terraced hillside where the six workers look after the homestays. Drawn from scratch with three.js.
import {WebGLRenderer,Scene,PerspectiveCamera,Color,Fog,Group,Mesh,MeshLambertMaterial,BoxGeometry,CylinderGeometry,SphereGeometry,ConeGeometry,IcosahedronGeometry,CapsuleGeometry,TorusGeometry,Shape,ExtrudeGeometry,CircleGeometry,InstancedMesh,Object3D,DirectionalLight,HemisphereLight,PCFSoftShadowMap,Vector3,DoubleSide,SRGBColorSpace,MeshBasicMaterial,PointLight,Points,BufferGeometry,Float32BufferAttribute,PointsMaterial} from 'three';
window.KPScene=(box,staff,tasks,LOOK,pick,late)=>{
const still=matchMedia('(prefers-reduced-motion:reduce)').matches,small=box.clientWidth<600;
const gl=new WebGLRenderer({antialias:true,powerPreference:'low-power'});gl.outputColorSpace=SRGBColorSpace;gl.setPixelRatio(Math.min(devicePixelRatio||1,small?2:1.75));gl.shadowMap.enabled=true;gl.shadowMap.type=PCFSoftShadowMap;gl.domElement.setAttribute('aria-hidden','true');
const sc=new Scene(),sky=new Color('#c3dcd6');sc.background=sky;sc.fog=new Fog(sky,34,70);const cam=new PerspectiveCamera(30,1,1,120);
const hemi=new HemisphereLight('#f4fbf6','#5d7a5c',2.1);sc.add(hemi);const sun=new DirectionalLight('#ffe2ad',2.6);sun.position.set(-9,15,9);sun.castShadow=true;sun.shadow.mapSize.set(small?1024:2048,small?1024:2048);Object.assign(sun.shadow.camera,{left:-13,right:13,top:12,bottom:-12,near:1,far:45});sun.shadow.bias=-.0006;sun.shadow.normalBias=.03;sc.add(sun);
const mats={},M=(c,o)=>mats[c+(o?JSON.stringify(o):'')]||=new MeshLambertMaterial({color:c,flatShading:true,...o});
const put=(g,geo,c,x=0,y=0,z=0,o={})=>{const m=new Mesh(geo,typeof c==='string'?M(c):c);m.position.set(x,y,z);if(o.r)m.rotation.set(...o.r);if(o.s)m.scale.set(...[].concat(o.s,o.s,o.s).slice(0,3));m.castShadow=o.cast!==false;m.receiveShadow=true;g.add(m);return m};
const box3=(w,h,d)=>new BoxGeometry(w,h,d),cyl=(a,b,h,n=10)=>new CylinderGeometry(a,b,h,n),ball=(r,n=1)=>new IcosahedronGeometry(r,n);
const wood='#8a5a33',dark='#5c3b22',pale='#e9dcc3',ink='#0f3b2e',gold='#f4b02e',red='#a3452c',leaf='#3f8f6b',cream='#f7f1e3';
let seed=7;const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;

/* ---- the hill ---- */
const slab=(pts,h,top,side,y)=>{const s=new Shape();pts.forEach(([x,z],i)=>i?s.lineTo(x,-z):s.moveTo(x,-z));const g=new ExtrudeGeometry(s,{depth:h,bevelEnabled:false});const m=new Mesh(g,[M(top),M(side)]);m.rotation.x=-Math.PI/2;m.position.y=y-h;m.receiveShadow=true;m.castShadow=true;sc.add(m)};
const edge=(a,b,z,bend,back)=>{const p=[];for(let i=0;i<=14;i++){const t=i/14,x=a+(b-a)*t;p.push([x,z+Math.sin(t*Math.PI)*bend+(i%2?.12:-.05)])}return[...p,[b+.6,back],[a-.6,back]]};
slab(edge(-10.6,10.6,5.2,2.4,-9.5),2.4,'#86b38c','#7a5a3c',0);
slab(edge(-10,10,.6,.9,-9.5),1,'#78aa82','#8a6744',1);
slab(edge(-8.8,8.8,-4,.7,-9.5),1,'#6a9f77','#8a6744',2);
// steps
for(const[x,z,y]of[[2.1,1.55,0],[-2.3,-3.3,1]])for(let i=0;i<4;i++)put(sc,box3(1.5,.25*(i+1),.3),'#cdbb9b',x,y+.125*(i+1),z+.5-i*.3);
// tea bushes along the terraces
const bush=[];for(const[a,b,z,bend,y]of[[-9.8,1,.6,.9,1],[3.4,9.8,.6,.9,1],[-8.6,-3.4,-4,.7,2],[-1.2,8.6,-4,.7,2],[-9.9,-2.2,5.2,2.4,0],[2.2,9.9,5.2,2.4,0]]){const lo=y===0?-10.6:y===1?-10:-8.8,hi=-lo;for(let x=a;x<=b;x+=.52){const t=(x-lo)/(hi-lo);bush.push([x+rnd()*.12,y+.14,z+Math.sin(t*Math.PI)*bend-.42+rnd()*.1,.27+rnd()*.09])}}
for(let r=0;r<3;r++)for(let x=-8.2;x<=8.2;x+=.6)if(Math.abs(x-3.4)>2.2)bush.push([x+rnd()*.2,2.14,-6.9-r*.75,.3+rnd()*.1]);
const im=new InstancedMesh(ball(1,0),new MeshLambertMaterial({color:'#ffffff',flatShading:true}),bush.length),o=new Object3D();bush.forEach(([x,y,z,s],i)=>{o.position.set(x,y,z);o.scale.set(s*1.15,s*.85,s);o.rotation.y=rnd()*3;o.updateMatrix();im.setMatrixAt(i,o.matrix);im.setColorAt(i,new Color(['#2f7f57','#3b8d5f','#27704c'][i%3]))});im.castShadow=im.receiveShadow=true;sc.add(im);
// trees and far hills
const tree=(x,y,z,s=1)=>{const g=new Group();put(g,cyl(.09,.13,.7,6),dark,0,.35,0);put(g,new ConeGeometry(.62,1.1,7),'#2b6b4c',0,1.05,0);put(g,new ConeGeometry(.48,1,7),'#347a57',0,1.6,0);put(g,new ConeGeometry(.3,.8,7),'#3f8a64',0,2.1,0);g.position.set(x,y,z);g.scale.setScalar(s);sc.add(g)};
[[-8,2,-5.4,1.1],[-6.6,2,-6.2,.9],[8.1,2,-5.4,1.2],[-9.2,1,-1.900,1],[9.2,1,-2.2,.95],[-9.6,0,3,.85],[9.5,0,2.900,1]].forEach(t=>tree(...t));
for(const[x,z,r,h,c]of[[-17,-22,11,9,'#9fc4bb'],[-4,-27,14,13,'#abcdc5'],[13,-24,13,10,'#a3c8bf'],[25,-20,10,7,'#98bfb5']])put(sc,new ConeGeometry(r,h,7),c,x,h/2-3,z,{cast:false,r:[0,x,0]});
const disc=put(sc,new CircleGeometry(2.6,40),new MeshBasicMaterial({color:'#f7c661',fog:false}),8,9.6,-34,{cast:false});
// evening lamps and stars, only used in dark mode
const lamps=[[-.2,2.9,-1.3,14],[-5.9,2.7,-1.2,12],[5.4,2.5,-1.4,12],[4.9,2.3,3.3,16],[-4.8,2.3,3.9,12],[.4,3.2,3.7,18],[3.7,4.4,-5.7,12]].map(([x,y,z,p])=>{const l=new PointLight('#ffc36b',p,7.5,1.7);l.position.set(x,y,z);sc.add(l);return l});
const sg=new BufferGeometry(),sp=[];for(let i=0;i<130;i++)sp.push((rnd()-.5)*76,3+rnd()*26,-37);sg.setAttribute('position',new Float32BufferAttribute(sp,3));const stars=new Points(sg,new PointsMaterial({color:'#dfe9ff',size:.16,fog:false}));sc.add(stars);

/* ---- the six work places ---- */
const place=(x,y,z,r=0)=>{const g=new Group();g.position.set(x,y,z);g.rotation.y=r;sc.add(g);return g};
const awning=(g,w,d,y,a,b)=>{const n=8;for(let i=0;i<n;i++)put(g,box3(w/n,.05,d),i%2?a:b,-w/2+w/n*(i+.5),y,0,{r:[.28,0,0]})};
const pack=(g,x,y,z,c,s=1)=>{put(g,box3(.26*s,.38*s,.12*s),c,x,y+.19*s,z);put(g,cyl(.06*s,.06*s,.01,12),gold,x,y+.17*s,z+.065*s,{r:[Math.PI/2,0,0],cast:false})};
{// Maya: a small homestay with a porch. The windows are lit, because someone is home
 const g=place(-.35,1,-2.1);put(g,box3(2.9,.14,1.9),'#b9a78a',0,.07,.1);put(g,box3(2.5,1.2,1.15),cream,0,.74,-.2);for(const s of[1,-1])put(g,box3(2.95,.09,1.08),leaf,0,1.66,-.2+s*.43,{r:[s*.62,0,0]});for(const x of[-1.2,1.2])put(g,cyl(.001,.62,.62,4),cream,x,1.6,-.2,{s:[.12,1,1],r:[0,Math.PI/4,0]});put(g,box3(3.02,.08,.14),red,0,1.98,-.2);put(g,box3(2.95,.07,.62),red,0,1.3,.62,{r:[.2,0,0]});for(const x of[-1.38,-.5,.5,1.38])put(g,cyl(.04,.04,1.1,6),dark,x,.68,.86);
 put(g,box3(.46,.84,.05),wood,0,.56,.39);put(g,ball(.035,1),gold,.15,.55,.43,{cast:false});for(const x of[-.82,.82]){put(g,box3(.6,.5,.04),wood,x,.78,.385);put(g,box3(.5,.4,.05),new MeshBasicMaterial({color:'#ffdf8a'}),x,.78,.39,{cast:false});put(g,box3(.03,.4,.06),wood,x,.78,.395,{cast:false})}
 put(g,box3(.7,.06,.26),wood,-.95,.36,.72);for(const x of[-1.22,-.68])put(g,box3(.06,.24,.22),dark,x,.24,.72);for(const[x,c]of[[.72,red],[1,gold],[1.28,'#d77aa0']]){put(g,cyl(.1,.075,.16,8),'#a8643c',x,.22,.84);put(g,ball(.12,1),'#3b8d5f',x,.37,.84);put(g,ball(.055,1),c,x+.03,.47,.88,{cast:false})}put(g,box3(.3,.62,.26),'#a8643c',.85,2.05,-.55)}
{// Bikram: a room that is ready, and the board that says which nights are taken
 const g=place(-6.1,1,-1.900,.18);put(g,box3(3,.1,1.9),'#9a6a41',0,.05,0);put(g,box3(3,2,.08),cream,0,1.05,-.9);put(g,box3(.08,2,1.8),cream,-1.46,1.05,0);put(g,box3(3.3,.09,1.2),red,0,2.36,.42,{r:[.36,0,0]});put(g,box3(3.3,.09,1.2),'#b85738',0,2.36,-.62,{r:[-.36,0,0]});for(const x of[-1.4,1.4])put(g,cyl(.05,.05,2.1,6),dark,x,1.05,.85);
 put(g,box3(1.3,.26,.95),wood,-.7,.24,-.35);put(g,box3(.07,.62,.95),dark,-1.36,.4,-.35);put(g,box3(1.24,.16,.9),'#ffffff',-.68,.44,-.35);put(g,box3(.72,.1,.94),'#6fa8c9',-.4,.5,-.35);put(g,box3(.3,.12,.34),cream,-1.1,.57,-.55);put(g,box3(.3,.12,.34),cream,-1.1,.57,-.16);
 put(g,box3(1.16,.9,.05),wood,.66,1.3,-.84);put(g,box3(1.06,.8,.03),'#fffaf0',.66,1.3,-.81,{cast:false});for(let i=0;i<15;i++)put(g,box3(.15,.15,.02),[1,2,3,7,11,12].includes(i)?gold:'#cfe0e6',.26+(i%5)*.2,1.5-Math.floor(i/5)*.22,-.785,{cast:false});
 put(g,box3(.5,.62,.4),wood,1.05,.41,-.6);put(g,cyl(.03,.03,.22,6),'#22302b',1.05,.83,-.6);put(g,new ConeGeometry(.15,.17,10),gold,1.05,.99,-.6)}
{// Tenzing: the front desk, two bags that have just arrived, and the jeep that brought them
 const g=place(-5.2,0,3.4,.2);put(g,box3(2.2,.09,.95),pale,0,.88,0);put(g,box3(2.1,.84,.07),wood,0,.42,.4);for(const[x,z]of[[-1,-.4],[1,-.4],[-1,.36],[1,.36]])put(g,box3(.08,.86,.08),dark,x,.43,z);put(g,box3(.34,.03,.42),cream,-.19,.94,0,{r:[0,.1,.05]});put(g,box3(.34,.03,.42),cream,.15,.94,-.03,{r:[0,.1,-.05]});put(g,box3(.025,.03,.3),red,.3,.97,-.02,{r:[0,.5,0]});put(g,cyl(.13,.15,.04,12),dark,-.72,.945,.1);put(g,new SphereGeometry(.12,12,8,0,6.3,0,1.57),gold,-.72,.965,.1);put(g,ball(.025,1),gold,-.72,1.1,.1);
 put(g,box3(.3,.16,.05),ink,.74,1,-.05,{r:[-.35,-.3,0]});put(g,box3(.5,.62,.26),red,1.52,.33,.28,{r:[0,-.35,0]});put(g,box3(.2,.05,.05),dark,1.52,.68,.28,{r:[0,-.35,0]});put(g,box3(.36,.44,.22),'#3d7ea6',1.2,.24,.72,{r:[0,.3,0]});put(g,box3(.15,.05,.04),dark,1.2,.49,.72,{r:[0,.3,0]});
 const s=new Group();for(const[x,z]of[[-.58,-.38],[.6,-.38],[-.58,.38],[.6,.38]])put(s,cyl(.24,.24,.16,14),'#22302b',x,.24,z,{r:[Math.PI/2,0,0]});put(s,box3(1.86,.42,.8),cream,0,.53,0);put(s,box3(1.9,.1,.84),leaf,0,.36,0);put(s,box3(1.16,.42,.74),'#2f4a52',-.28,.93,0);put(s,box3(1.24,.07,.8),cream,-.28,1.16,0);for(const x of[-.87,-.28,.31])put(s,box3(.05,.42,.77),cream,x,.93,0);for(const z of[-.26,.26])put(s,ball(.075,1),gold,.94,.56,z,{cast:false});put(s,box3(.5,.2,.5),'#c69a63',-.45,1.3,.02,{r:[0,.15,0]});put(s,box3(.34,.17,.4),red,.06,1.28,-.04,{r:[0,-.2,0]});s.position.set(-2,0,1.05);s.rotation.y=.5;g.add(s)}
let puffs=[];{// Anju: a cup of tea for every guest
 const g=place(5,0,3.2,-.2);put(g,cyl(1,1.05,.85,14),leaf,0,.42,0);put(g,cyl(1.12,1.12,.07,14),pale,0,.88,0);put(g,cyl(.04,.04,2.6,6),dark,0,1.3,0);put(g,new ConeGeometry(1.75,.62,10),red,0,2.75,0);put(g,cyl(.23,.27,.3,10),'#c9d3cf',.5,1.07,.35);put(g,new ConeGeometry(.2,.14,10),'#aab8b3',.5,1.290,.35);put(g,cyl(.03,.05,.3,6),'#c9d3cf',.8,1.12,.35,{r:[0,0,-.9]});for(const[x,z]of[[-.35,.6],[-.05,.75],[-.6,.3]])put(g,cyl(.08,.06,.12,8),'#d2813a',x,.97,z);for(const[x,z]of[[-1.5,.7],[-.4,1.7]]){put(g,cyl(.24,.24,.07,10),wood,x,.55,z);put(g,cyl(.05,.12,.55,6),dark,x,.27,z)}
 puffs=[0,1,2].map(i=>{const m=put(g,ball(.1,1),new MeshLambertMaterial({color:'#fff',transparent:true,opacity:.6}),.5,1.45,.35,{cast:false});m.userData.t=i/3;return m})}
{// Dorji: accounts desk
 const g=place(6.1,1,-1.800,-.18);put(g,box3(1.900,.08,.9),wood,0,.82,0);put(g,box3(.5,.78,.8),dark,-.65,.4,0);put(g,box3(.08,.8,.8),dark,.88,.4,0);put(g,box3(.5,.05,.38),cream,-.1,.89,.05,{r:[0,.1,0]});put(g,box3(.03,.06,.38),red,-.1,.9,.05,{r:[0,.1,0]});put(g,box3(.4,.26,.3),ink,.55,.99,0);for(let i=0;i<4;i++)put(g,cyl(.08,.08,.035,10),gold,.2,.88+i*.036,-.24);put(g,cyl(.02,.02,.5,6),'#22302b',-.72,1.1,-.25);put(g,new ConeGeometry(.17,.2,10),gold,-.66,1.38,-.2);
 for(const x of[-1.35,1.35])put(g,cyl(.05,.05,2.5,6),dark,x,1.25,-.75);put(g,box3(2.8,.9,.06),'#6d4761',0,2,-.75);[.3,.5,.42,.68].forEach((v,i)=>put(g,box3(.3,v,.03),gold,-.75+i*.5,1.66+v/2,-.71,{cast:false}))}
let wheel;{// Prerna: lookout
 const g=place(3.4,2,-6.2);for(const[x,z]of[[-.8,-.8],[.8,-.8],[-.8,.8],[.8,.8]])put(g,cyl(.07,.09,1.2,6),dark,x,.6,z);put(g,box3(2.2,.12,2.2),wood,0,1.22,0);for(let i=0;i<4;i++)put(g,box3(.8,.08,.28),wood,1.5,.25+i*.27,.55-i*.05);for(const[w,d,x,z]of[[2.2,.05,0,-1.05],[.05,2.2,-1.05,0]])for(const y of[1.55,1.85])put(g,box3(w,.05,d),pale,x,y,z);
 put(g,box3(1.35,.85,.07),'#16463a',-.25,2.2,-.95);[.2,.32,.28,.45,.55].forEach((v,i)=>put(g,box3(.15,v,.03),i===4?gold:'#7fc4a2',-.75+i*.25,1.86+v/2,-.9,{cast:false}));
 wheel=new Group();put(wheel,cyl(.09,.13,.85,10),gold,0,0,0,{r:[Math.PI/2-.3,0,0]});wheel.position.set(.72,2.05,.35);g.add(wheel);put(g,cyl(.03,.03,.8,6),dark,.72,1.65,.35)}
// lanterns
const poles=[[-3.1,0,2.2],[3.9,0,1.900]];for(const[x,y,z]of poles)put(sc,cyl(.05,.07,3.1,6),dark,x,y+1.55,z);for(let i=1;i<9;i++){const t=i/9,x=-3.1+7*t,y=3-Math.sin(t*Math.PI)*.75,z=2.2-.3*t;put(sc,ball(.1,1),new MeshBasicMaterial({color:i%2?'#ffd37a':'#fff0c9'}),x,y,z,{cast:false})}
// notice board: one yellow note for each thing that needs you
const board=place(-.7,0,2.600);for(const x of[-1.05,1.05])put(board,cyl(.06,.07,2.2,6),dark,x,1.1,0);put(board,box3(2.4,1.25,.1),wood,0,1.55,0);put(board,box3(2.2,1.05,.04),'#d8b98a',0,1.55,.06);put(board,box3(2.7,.08,.5),ink,0,2.26,0,{r:[.12,0,0]});const notes=new Group();board.add(notes);

/* ---- people ---- */
const HOME={catalogue:[1.45,-1.3],stock:[-4.35,-.95],orders:[-4.7,2.300],care:[3.6,2.900],accounts:[4.75,-1.1],website:[4.9,-5.1]},FACE={catalogue:-1.9,stock:-2.3,orders:.15,care:1.4,accounts:1.7,website:-2.1},SPOT=['orders','care','catalogue','stock','accounts','website'];
const Y=z=>z>2.05?0:z>1.15?(2.05-z)/.9:z>-2.8?1:z>-3.7?1+(-2.8-z)/.9:2;
const route=id=>{const h=HOME[id],i=SPOT.indexOf(id),end=[-2.75+i*.82,3.45+(i%2)*.8],p=[h];if(h[1]<-3.7)p.push([-2.3,-4.3],[-2.3,-2.3]);if(h[1]<1)p.push([2.1,.75],[2.1,2.500]);if(id==='care')p.push([2.4,3.4]);if(id==='orders')p.push([-3,3.4]);p.push(end);return p};
function person(id){
 const f=LOOK[id],g=new Group(),b=new Group(),S=new Group();g.add(S);S.scale.setScalar(1.16);S.add(b);const skin=f.skin;
 const limb=(x,y,r,l,c,tip)=>{const p=new Group();p.position.set(x,y,0);put(p,new CapsuleGeometry(r,l,3,8),c,0,-l/2-r*.4,0);if(tip)put(p,ball(r*1.08,1),tip,0,-l-r*1.3,0);b.add(p);return p};
 const legs=[limb(-.11,.62,.085,.38,'#2d3f3a','#1c2824'),limb(.11,.62,.085,.38,'#2d3f3a','#1c2824')];put(b,cyl(.17,.27,.66,10),f.coat,0,.9,0);put(b,cyl(.272,.285,.1,10),f.coat,0,.6,0);put(b,box3(.24,.42,.04),cream,0,.83,.225,{r:[-.13,0,0]});
 const arms=[limb(-.24,1.17,.065,.34,f.coat,skin),limb(.24,1.17,.065,.34,f.coat,skin)];put(b,cyl(.07,.08,.12,8),skin,0,1.26,0);const hd=new Group();hd.position.y=1.47;b.add(hd);put(hd,new SphereGeometry(.2,14,12),skin,0,0,0,{s:[1,1.1,1]});for(const x of[-.07,.07])put(hd,new SphereGeometry(.022,8,6),'#1d1713',x,.02,.19,{cast:false});
 const H=f.hair;if(f.cut==='cap'){put(hd,new SphereGeometry(.215,14,8,0,6.3,0,1.45),ink,0,.05,0);put(hd,box3(.26,.03,.16),'#0a2b21',0,.075,.22)}else{put(hd,new SphereGeometry(.222,14,10,0,6.3,0,1.35),H,0,.05,-.025);put(hd,new SphereGeometry(.21,12,10),H,0,.02,-.055,{s:[1,1,.85]});if(f.cut==='long')put(hd,new CapsuleGeometry(.14,.22,3,8),H,0,-.2,-.12);if(f.cut==='bob')put(hd,new SphereGeometry(.23,12,8),H,0,-.06,-.07,{s:[1.02,.9,.8]});if(f.cut==='bun')put(hd,ball(.1,1),H,0,.24,-.1)}
 const h=HOME[id];g.position.set(h[0],Y(h[1]),h[1]);g.rotation.y=FACE[id];sc.add(g);return{id,g,b,legs,arms,hd,path:route(id),at:0,mode:'work',t:1+rnd()*7,k:0,ph:rnd()*6,on:true}}
const crew=staff.map(s=>person(s.id)),tag=staff.map(s=>{const e=document.createElement('button');e.type='button';e.className='tag';e.onclick=()=>pick(s.id);box.append(e);return e});
const bt=document.createElement('button');bt.type='button';bt.className='tag';bt.dataset.go='today';box.append(bt);
function update(st,ts){staff=st;tasks=ts;crew.forEach((c,i)=>{const s=st.find(x=>x.id===c.id),n=ts.filter(t=>t.staff_id===c.id).length;c.on=s.enabled;c.n=n;tag[i].innerHTML='';const b=document.createElement('span');b.textContent=s.name;const m=document.createElement('small');m.textContent=!s.enabled?'Off':n?n+' for you':'All good';tag[i].append(b,m);tag[i].classList.toggle('off',!s.enabled);tag[i].setAttribute('aria-label',`${s.name}, ${s.role}: ${m.textContent}`)});
 notes.clear();const n=Math.min(ts.length,15);for(let i=0;i<n;i++)put(notes,box3(.3,.25,.015),i%4===3?'#f7d98c':gold,-.84+(i%5)*.42,1.88-Math.floor(i/5)*.33,.09,{r:[0,0,(i*37%7-3)*.03],cast:false});bt.textContent=box.clientWidth<600?ts.length+' to do':ts.length?`${ts.length} ${ts.length===1?'thing needs':'things need'} you`:'Nothing needs you';if(still)frame(0)}
/* ---- movement ---- */
const v=new Vector3();function step(c,d,T){
 if(!c.on){c.b.rotation.set(0,0,0);c.hd.rotation.x=.35;c.arms.forEach(a=>a.rotation.set(0,0,0));c.legs.forEach(a=>a.rotation.x=0);const h=HOME[c.id];c.g.position.set(h[0],Y(h[1]),h[1]);c.mode='work';c.t=3;return}
 c.t-=d;c.hd.rotation.x=0;
 if(c.mode==='walk'){const to=c.path[c.at],p=c.g.position,dx=to[0]-p.x,dz=to[1]-p.z,l=Math.hypot(dx,dz),sp=(c.fast?2.7:1.45)*d;c.k+=sp*4.6;if(l<=sp){p.x=to[0];p.z=to[1];c.at+=c.dir;if(c.at<0||c.at>=c.path.length){c.mode=c.dir>0?'pin':'work';c.t=c.dir>0?2.4:7+rnd()*12;c.fast=false}}else{p.x+=dx/l*sp;p.z+=dz/l*sp;let r=Math.atan2(dx,dz)-c.g.rotation.y;r=Math.atan2(Math.sin(r),Math.cos(r));c.g.rotation.y+=r*Math.min(1,d*9)}
  p.y=Y(p.z);const s=Math.sin(c.k);c.legs[0].rotation.x=s*.6;c.legs[1].rotation.x=-s*.6;c.arms[0].rotation.x=-s*.5;c.arms[1].rotation.x=s*.5;c.b.position.y=Math.abs(Math.cos(c.k))*.035;return}
 c.b.position.y=0;c.legs.forEach(a=>a.rotation.x*=.8);const face=c.mode==='pin'?Math.PI:FACE[c.id];let r=face-c.g.rotation.y;r=Math.atan2(Math.sin(r),Math.cos(r));c.g.rotation.y+=r*Math.min(1,d*6);
 const w=T*2.1+c.ph;if(c.mode==='pin'){c.arms[1].rotation.x=-2.3+Math.sin(T*7)*.12;c.arms[0].rotation.x=-.5}else{c.arms[0].rotation.x=-.85+Math.sin(w)*.28;c.arms[1].rotation.x=-.85+Math.cos(w*1.13)*.28;c.hd.rotation.y=Math.sin(w*.33)*.35}
 if(c.t<=0){if(c.mode==='pin'){c.mode='walk';c.dir=-1;c.at=c.path.length-2}else if(c.n||c.fast||rnd()<.3){c.mode='walk';c.dir=1;c.at=1}else c.t=6+rnd()*8}}
let W=0,H=0,turn=0,want=0;function size(){W=box.clientWidth;H=box.clientHeight;gl.setSize(W,H,false);cam.aspect=W/H;cam.updateProjectionMatrix()}
function frame(d,T=0){turn+=(want-turn)*Math.min(1,d*8||1);const far=Math.max(27,41/Math.max(.55,cam.aspect)*.92),a=turn;sc.fog.near=far+7;sc.fog.far=far+46;cam.position.set(Math.sin(a)*far*.86,far*.52+1,Math.cos(a)*far*.86-1);cam.lookAt(0,cam.aspect<1?.4:.7,-.9);cam.updateMatrixWorld();
 if(d){crew.forEach(c=>step(c,d,T));for(const m of puffs){const t=m.userData.t=(m.userData.t+d*.28)%1;m.position.y=1.42+t*.95;m.position.x=.5+Math.sin(t*5)*.09;m.scale.setScalar(.6+t*1.1);m.material.opacity=.55*(1-t)}wheel.rotation.y=Math.sin(T*.35)*.7}
 const show=(e,x,y,z)=>{v.set(x,y,z).project(cam);const w=e.offsetWidth/2+4;e.style.transform=`translate(${Math.max(w,Math.min(W-w,(v.x+1)/2*W))-e.offsetWidth/2}px,${Math.max(30,(1-v.y)/2*H)-e.offsetHeight}px)`;e.style.zIndex=Math.round((1-v.z)*1e4)};
 crew.forEach((c,i)=>show(tag[i],c.g.position.x,c.g.position.y+2.35,c.g.position.z));show(bt,-.7,2.62,2.6);gl.render(sc,cam)}
function night(d){sky.set(d?'#16252f':'#c3dcd6');sc.fog.color.copy(sky);hemi.color.set(d?'#7f9cc4':'#f4fbf6');hemi.groundColor.set(d?'#22342f':'#5d7a5c');hemi.intensity=d?.85:2.1;sun.color.set(d?'#a9c0ee':'#ffe2ad');sun.intensity=d?.85:2.6;disc.material.color.set(d?'#eef2fa':'#f7c661');disc.scale.setScalar(d?.62:1);lamps.forEach(l=>l.visible=d);stars.visible=d;if(still)frame(0)}
/* ---- running ---- */
let raf=0,last=0,seen=true,dead=false;const loop=t=>{raf=0;if(dead||!box.isConnected)return stop();const d=Math.min(.05,(t-last)/1000||.016);last=t;frame(d,t/1000);if(seen&&!document.hidden)raf=requestAnimationFrame(loop)},wake=()=>{if(!raf&&!still&&!dead&&seen&&!document.hidden){last=performance.now();raf=requestAnimationFrame(loop)}};
const io=new IntersectionObserver(e=>{seen=e[0].isIntersecting;wake()}),ro=new ResizeObserver(()=>{if(!box.clientWidth)return;size();if(still||!raf)frame(still?0:.001,last/1000)});
let drag=null;gl.domElement.onpointerdown=e=>{drag=[e.clientX,want]};const mv=e=>{if(drag){want=Math.max(-.62,Math.min(.62,drag[1]-(e.clientX-drag[0])/W*1.8));if(still)frame(0)}},up=()=>drag=null;addEventListener('pointermove',mv);addEventListener('pointerup',up);addEventListener('pointercancel',up);document.addEventListener('visibilitychange',wake);
function stop(){dead=true;cancelAnimationFrame(raf);io.disconnect();ro.disconnect();removeEventListener('pointermove',mv);removeEventListener('pointerup',up);removeEventListener('pointercancel',up);document.removeEventListener('visibilitychange',wake);gl.dispose();gl.forceContextLoss()}
box.querySelector('.wait')?.remove();box.prepend(gl.domElement);size();night(!!late);update(staff,tasks);frame(.001);io.observe(box);ro.observe(box);wake();
return{update,night,busy(){crew.forEach(c=>{if(c.on&&c.mode==='work'){c.fast=true;c.t=rnd()*.8}})},stop,poke(s){for(let i=0;i<s*30;i++)frame(1/30,i/30)}}};
