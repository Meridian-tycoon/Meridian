// Pulls goods, operations and cities out of the web game's index.html into a Luau module.
const fs=require('fs'),path=require('path');
const html=fs.readFileSync(path.join(__dirname,'../../index.html'),'utf8');
const lines=html.split('\n');
const start=lines.findIndex(l=>l.startsWith('const G={'));
const end=lines.findIndex((l,i)=>i>start&&l.startsWith('const OP=Object.fromEntries'));
const code=lines.slice(start,end).join('\n');
const vm=require('vm');
const cl=lines.findIndex(l=>l.startsWith('const CITIES=cityPermBuild(['));
let ce=cl;while(!/\)\s*;?\s*(\/\/.*)?$/.test(lines[ce])||!lines.slice(cl,ce+1).join('\n').match(/^const CITIES=cityPermBuild\([\s\S]*\)\s*;?\s*(\/\/.*)?$/))ce++;
const ctx={cityPermBuild:x=>x};vm.createContext(ctx);
vm.runInContext(code+'\n'+lines.slice(cl,ce+1).join('\n')+'\nthis.G=G;this.OPS=OPS;this.CITIES=CITIES;',ctx);
const {G,OPS,CITIES}=ctx;
const lua=v=>{if(Array.isArray(v))return'{'+v.map(lua).join(',')+'}';if(v&&typeof v==='object')return'{'+Object.entries(v).map(([k,x])=>`[${JSON.stringify(k)}]=${lua(x)}`).join(',')+'}';if(typeof v==='string')return JSON.stringify(v);return String(v)};
// Mark 2026-12-12: no cannabis on Roblox (Roblox rules ban drug content).
// Mark 2026-12-12 later: bring those businesses over so dev imports keep every site. On Roblox they are a plain
// ornamental-flower chain (same keys and numbers, no drug names or content).
// Mark 2026-12-16: Roblox game is 17+ so alcohol stays, but no drugs at all (the flower chain is web-only).
const NO_RBX=new Set(['cannabis','prerolls','edibles','thcoil']);
const NO_RBX_BIZ=new Set(['dispensary']);
const RBX_GOOD={cannabis:'Flowers',prerolls:'Bouquets',edibles:'Candied flowers',thcoil:'Flower perfume'};
const RBX_OP={weedfarm:'Recreational Flower farm',rollery:'Recreational Flower workshop',edibles:'Recreational Flower kitchen',thcext:'Recreational Flower distillery'};
const goods={};for(const[k,[n,p,t]]of Object.entries(G)){if(k==='tools'||(t==='gov'&&!['launches','lice','ilm','kreep','anor','rglass','he3','dice','hem','jar','oliv','perc','mbas','armored','engines','satellites'].includes(k))||NO_RBX.has(k))continue;goods[k]={name:RBX_GOOD[k]||n,price:p,tier:t==='gov'?99:t};if(t==='gov')goods[k].gov=true}
const ops=OPS.filter(o=>!o.gone&&Object.keys(o.out||{}).every(g=>goods[g])&&Object.keys(o.in||{}).every(g=>goods[g]))
  .map(o=>({key:o.k,name:RBX_OP[o.k]||o.n,cat:o.cat,inputs:o.in||{},outputs:o.out,upkeep:o.up,cost:o.build,deposit:o.dep||null,tech:o.req||null,rp:o.rp||0,gate:o.gate||null}));  // gate: "uranium" = needs the World Council nuclear licence (web OP uramine, runIndustry)
// Research tree (TECH, TIERS).
const tsl=lines.findIndex(l=>l.startsWith('const TIERS='));const tel=lines.findIndex((l,i)=>i>tsl&&l.startsWith('const TK='));
const tctx={S:{},hasTech:()=>false};vm.createContext(tctx);vm.runInContext(lines.slice(tsl,tel).join('\n')+'\nthis.TIERS=TIERS;this.TECH=TECH;',tctx);
const tech=tctx.TECH.map(t=>({key:t.k,tier:t.t,name:t.n,desc:t.d,rp:t.rp,cash:t.cash,req:t.req||[],gov:!!t.gov,need:!!t.need,fx:t.fx||{}}));
// Life: jobs, homes and shop items (personal needs).
const jl=lines.findIndex(l=>l.startsWith('const JOBS=['));
const je=lines.findIndex((l,i)=>i>jl&&l.startsWith('const JK='));
const hl=lines.findIndex(l=>l.startsWith('const HOMES=['));
const he=lines.findIndex((l,i)=>i>hl&&l.startsWith('const HK='));
const il=lines.findIndex(l=>l.startsWith('const ITEMS=['));
const ie=lines.findIndex((l,i)=>i>il&&l.startsWith('const itemPrice'));
const lctx={deps:c=>c.dep||[],hasEdu:()=>false,S:{},DAYMS:36e5,Date};vm.createContext(lctx);
vm.runInContext(lines.slice(jl,je).join('\n')+'\n'+lines.slice(hl,he).join('\n')+'\n'+lines.slice(il,ie).join('\n')+'\nthis.JOBS=JOBS;this.HOMES=HOMES;this.ITEMS=ITEMS;this.JREQ=typeof JREQ==="undefined"?{}:JREQ;this.EDU=typeof EDU==="undefined"?[]:EDU;',lctx);
const jobs=lctx.JOBS.map(j=>({key:j.k,name:j.n,wage:j.w,exp:j.exp||0,desc:j.d,req:lctx.JREQ[j.k]||[]}));
const edu=lctx.EDU.map(e=>({key:e.k,name:e.n,type:e.t,hours:e.h,cost:e.c,req:e.req||'',uni:!!e.uni,desc:e.d}));
const homes=lctx.HOMES.map(h=>({key:h.k,name:h.n,rent:h.r,buy:h.buy||0,desc:h.d}));
const items=lctx.ITEMS.map(i=>({key:i.k,name:i.n,price:i.p,cat:i.cat,h:i.h||0,f:i.f||0,m:i.m||0}));
// Retail businesses (BIZ).
const bl=lines.findIndex(l=>l.startsWith('const BIZ=['));
const be=lines.findIndex((l,i)=>i>bl&&l.startsWith('];'));
const bctx={};vm.createContext(bctx);vm.runInContext(lines.slice(bl,be+1).join('\n')+'\nthis.BIZ=BIZ;',bctx);
const RBX_BIZ={dispensary:['Recreational Flower','Sells recreational flowers, bouquets, candied flowers and flower perfume.']};
const biz=bctx.BIZ.filter(b=>!NO_RBX_BIZ.has(b.k)).map(b=>({key:b.k,name:RBX_BIZ[b.k]?RBX_BIZ[b.k][0]:b.n,desc:RBX_BIZ[b.k]?RBX_BIZ[b.k][1]:b.d,cost:b.cost,gross:b.gross,up:b.up,...(b.co?{co:true}:{})}));
// City Market Leader + antitrust tuning (MLD). Web times are ms (1 game day = 1 real hour), Luau gets seconds.
const mll=lines.findIndex(l=>l.startsWith('const MLD='));
const mctx={DAYMS:36e5};vm.createContext(mctx);vm.runInContext(lines[mll].replace(/^const MLD=/,'this.MLD='),mctx);
const mld={...mctx.MLD,wait:mctx.MLD.wait/1000,cd:mctx.MLD.cd/1000};
// Freight: tonnes per unit (TPU) and vehicles (VEH).
const tl=lines.findIndex(l=>l.startsWith('const TPU='));const vl=lines.findIndex(l=>l.startsWith('const VEH='));
const fctx={};vm.createContext(fctx);vm.runInContext(lines[tl]+'\n'+lines.slice(vl,vl+3).join('\n')+'\nthis.TPU=TPU;this.VEH=VEH;',fctx);
const tpu=Object.fromEntries(Object.entries(fctx.TPU).filter(([k])=>!NO_RBX.has(k)));const veh=Object.entries(fctx.VEH).map(([k,v])=>({key:k,name:v.n,cls:v.cls,cap:v.cap,spd:v.spd,cost:v.cost,km:v.km}));
// Anonymous war funding (WFCFG + its back/cr parts, WFHOT hotspots, TENSX click sizes). Times stay in game days (1 day = 1 real hour).
const wfl=lines.findIndex(l=>l.startsWith('const WFCFG={'));const wfe=lines.findIndex((l,i)=>i>wfl&&/^\s*feed:.*\};/.test(l));
const wfx=[lines.find(l=>l.startsWith('WFCFG.back=')),lines.find(l=>l.startsWith('WFCFG.cr=')),lines.find(l=>l.startsWith('const WFHOT=')),(lines.find(l=>l.startsWith('const TENSX='))||'').split(',tensX=')[0]+';'];
const wctx={};vm.createContext(wctx);vm.runInContext(lines.slice(wfl,wfe+1).join('\n')+'\n'+wfx.join('\n')+'\nthis.WFCFG=WFCFG;this.WFHOT=WFHOT;this.TENSX=TENSX;',wctx);
const wfcfg={...wctx.WFCFG,hot:wctx.WFHOT,tensx:wctx.TENSX};
const cities=CITIES.map(c=>({name:c.name,country:c.country,lon:c.lon,lat:c.lat,size:c.size,deposits:c.dep||[],jobs:lctx.JOBS.filter(j=>!j.ok||j.ok(c)).map(j=>j.k)}));
const out=`-- GENERATED by roblox/tools/export_data.js from index.html. Do not edit by hand.\nreturn {\n\tGoods=${lua(goods)},\n\tOps=${lua(ops)},\n\tCities=${lua(cities)},\n\tJobs=${lua(jobs)},\n\tHomes=${lua(homes)},\n\tItems=${lua(items)},\n\tEdu=${lua(edu)},\n\tBiz=${lua(biz)},\n\tTpu=${lua(tpu)},\n\tVeh=${lua(veh)},\n\tTech=${lua(tech)},\n\tTiers=${lua(tctx.TIERS)},\n\tAntitrust=${lua(mld)},\n\tWarFund=${lua(wfcfg)},\n\tGoodOrder=${lua(Object.keys(G).filter(g=>g!=='tools'))},\n}\n`;
fs.writeFileSync(path.join(__dirname,'../src/shared/GameData.lua'),out.replace(/\[("[A-Za-z_][A-Za-z0-9_]*")\]=/g,(m,k)=>JSON.parse(k)+'='));
console.log(Object.keys(goods).length,'goods',ops.length,'ops',cities.length,'cities');
