// Renders the web game's flagSvg(country) for every country to a small PNG (60x40) -> flags.json.
// Run with the same local harness as export_interiors (index.html served on :8811 with window.__dbg).
const { chromium } = require('playwright');
(async()=>{
 const b=await chromium.launch();
 const pg=await b.newPage();
 await pg.route('**/*',r=>{const u=r.request().url();
   if(u.includes('three.min.js'))return r.fulfill({path:'/tmp/ex/site/three.min.js',contentType:'application/javascript'});
   if(u.startsWith('http://localhost:8811'))return r.continue();
   return r.fulfill({status:200,body:''});});
 await pg.addInitScript(()=>{localStorage.setItem('meridian-guest','1');localStorage.setItem('meridian-dev','1')});
 await pg.goto('http://localhost:8811/index.html');
 await pg.waitForFunction(()=>window.__dbg,null,{timeout:60000});
 await pg.waitForTimeout(2000);
 const out=await pg.evaluate(async()=>{const names=window.__dbg('COUNTRIES.slice()');const flagSvg=window.__dbg('flagSvg');const res={};
  for(const n of names){const svg=flagSvg(n);if(!svg)continue;const s=svg.startsWith('<svg')?svg:null;if(!s)continue;
   const img=new Image();img.src='data:image/svg+xml;charset=utf-8,'+encodeURIComponent(s);await img.decode().catch(()=>{});
   const c=document.createElement('canvas');c.width=60;c.height=40;const g=c.getContext('2d');try{g.drawImage(img,0,0,60,40)}catch(e){continue}res[n]=c.toDataURL('image/png')}
  return res});
 require('fs').writeFileSync(process.argv[2]||'/tmp/ex/out/flags.json',JSON.stringify(out));
 console.log(Object.keys(out).length);
 await b.close();
})();
