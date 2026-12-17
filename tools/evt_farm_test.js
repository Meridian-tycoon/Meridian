// Stub test for weekly-event anti-farm scoring (Harvest/Oil net of market buys, Freight Rush each unit once, Construction Boom seeded ramp).
// Serve the repo (python3 -m http.server 8731) then: NODE_PATH=$(npm root -g) node tools/evt_farm_test.js http://localhost:8731/index.html stub
// Without "stub" it only loads the page and lists script errors. Fakes Date.now to land in each event week; the page is patched in-flight to expose internals.
// usage: node pw.js <url> [stub]  -> prints page errors; with "stub" runs the event scoring stub test
const {chromium}=require(process.env.PWMOD||'playwright');
(async()=>{const url=process.argv[2],stub=process.argv[3]==='stub';const b=await chromium.launch();const ctx=await b.newContext();const p=await ctx.newPage();const errs=[];
 p.on('pageerror',e=>errs.push('pageerror: '+e.message));p.on('console',m=>{if(m.type()==='error')errs.push('console: '+m.text().slice(0,200))});
 if(stub)await p.route('**/index.html',async r=>{const res=await r.fetch();let t=await res.text();t=t.replace('window.__evt={','window.__evtT={sellGood,buyGood,depart,runFleet,CITIES,VEH,vcls,ensureWh,px,get S(){return S}};window.__evt={');await r.fulfill({response:res,body:t})});
 await p.goto(url,{waitUntil:'load'});await p.waitForTimeout(6000);
 if(stub){const r=await p.evaluate(STUB);console.log(JSON.stringify(r,null,1))}
 console.log('ERRORS',errs.length);for(const e of errs)console.log(' ',e);await b.close()})();
const STUB=`(()=>{const {sellGood,buyGood,depart,runFleet,CITIES,VEH,vcls,ensureWh,px}=window.__evtT,S=window.__evtT.S;const out={},E=window.__evt,ok=(n,c,x)=>{out[n]=(c?'PASS':'FAIL')+(x!==undefined?' '+JSON.stringify(x):'')};
 const K=["rush","tour","harvest","build","tech","oil"],cw=E.wk(Date.now());const wkOf=k=>{for(let w=cw;w<cw+7;w++)if(E.kind(w).k===k)return w};
 const t0=w=>(w*7+4)*864e5,realNow=Date.now;let fake=0;Date.now=()=>fake||realNow.call(Date);const at=t=>{fake=t;E.WEV.c.t=0;E.WEV.doc=null};
 const c=CITIES.find(x=>x.size>=4),d=CITIES.find(x=>x.size>=4&&x.id!==c.id);
 const sc=w=>+(E.S().s[w]||0);
 // Harvest: own wheat scores; buy-then-sell loop scores ~0
 let w=wkOf("harvest");at(t0(w)+36e5);delete S.evt.nx;
 let s0=sc(w),r=sellGood(c,"wheat",100),own=sc(w)-s0;ok("harvest own wheat scores full",Math.abs(own-r/1000)<1e-6,{pts:own.toFixed(2)});
 s0=sc(w);let B=buyGood(c,"wheat",100);B.commit();let r2=sellGood(c,"wheat",100);ok("harvest buy+sell loop scores max(0,sale-cost)",Math.abs((sc(w)-s0)-Math.max(0,r2-B.v)/1000)<1e-6,{paid:Math.round(B.v),sold:Math.round(r2),pts:(sc(w)-s0).toFixed(2)});
 delete S.evt.nx;s0=sc(w);B=buyGood(c,"wheat",50,1);B.commit();r2=sellGood(c,"wheat",50);ok("supermarket stock buy doesn't offset",Math.abs((sc(w)-s0)-r2/1000)<1e-6);
 // last week's purchase offsets this week's sale
 at(t0(w)-2*864e5);delete S.evt.nx;B=buyGood(c,"bread",40);B.commit();at(t0(w)+2*36e5);s0=sc(w);r2=sellGood(c,"bread",40);ok("stockpile bought last week offsets",Math.abs((sc(w)-s0)-Math.max(0,r2-B.v)/1000)<1e-6,{paid:Math.round(B.v),sold:Math.round(r2)});
 // Oil
 w=wkOf("oil");at(t0(w)+36e5);delete S.evt.nx;s0=sc(w);r=sellGood(c,"fuel",100);ok("oil own fuel scores",Math.abs(sc(w)-s0-r/1000)<1e-6);
 s0=sc(w);B=buyGood(c,"fuel",100);B.commit();r2=sellGood(c,"fuel",100);ok("oil wash loop ~0",sc(w)-s0<=Math.max(0,r2-B.v)/1000+1e-9,{pts:(sc(w)-s0).toFixed(2)});
 // Rush: real depart + runFleet with a truck shuttling the same ore
 w=wkOf("rush");at(t0(w)+36e5);delete S.evt.nx;const vk=Object.keys(VEH).find(k=>vcls(k)==="truck");S.cash=1e9;ensureWh(c);ensureWh(d);
 S.inv[c.id].ore=20;const v={id:999001,type:vk,city:c.id,paid:0,cond:100};const keep=S.fleet;S.fleet=[v];
 const leg=(A,Bc)=>{const s=sc(w);const okd=depart(v,A,Bc,A===c&&S.inv[c.id].coal?"coal":"ore",Date.now());v._cap=JSON.stringify(v.cargo);v.arr=Date.now()-1;runFleet(Date.now());return {okd,pts:+(sc(w)-s).toFixed(3)}};
 const l1=leg(c,d),l2=leg(d,c),l3=leg(c,d);S.fleet=keep;
 ok("rush first delivery scores",l1.okd&&l1.pts>0,l1);ok("rush shuttle back scores 0",l2.okd&&l2.pts===0,l2);ok("rush shuttle again scores 0",l3.okd&&l3.pts===0,l3);
 S.inv[c.id].coal=10;B=buyGood(c,"coal",10);B.commit();S.inv[c.id].coal=20;S.fleet=[v];v.city=c.id;const l4=leg(c,d);l4.cap=v._cap;l4.led=JSON.stringify(E.led().r);S.fleet=keep;ok("rush: 10 bought + 10 own coal scores only own half",l4.pts>0&&Math.abs(l4.pts-10*px(d,"coal")/1000)<1e-3,l4);
 // Build: boom ramp from hash, flip score only for in-week homes
 w=wkOf("build");const bm=E.boom(w);at(t0(w)+1);const pfStart=E.propF();at(bm.at+864e5+1);const pfPeak=E.propF();
 ok("boom not active at Monday 00:00 (unless it starts then)",bm.at-t0(w)<1000||pfStart===1,{startH:((bm.at-t0(w))/36e5).toFixed(1),lift:bm.lift.toFixed(3)});ok("boom full lift a day after start",Math.abs(pfPeak-1-bm.lift)<1e-9,{pfPeak});
 ok("flip bought before week doesn't score",!E.flipok({t:t0(w)-1000}));ok("flip bought in week scores",E.flipok({t:t0(w)+1000}));
 Date.now=realNow;E.WEV.c.t=0;return out})()`;
