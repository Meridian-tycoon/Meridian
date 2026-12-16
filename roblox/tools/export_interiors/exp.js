const { chromium } = require('playwright');
const fs=require('fs');
const which=process.argv[2]||'hq';
(async()=>{
 const b=await chromium.launch({args:['--use-gl=swiftshader','--enable-webgl','--ignore-gpu-blocklist']});
 const pg=await b.newPage({viewport:{width:1280,height:800}});
 pg.on('pageerror',e=>console.log('PAGEERR',String(e).slice(0,200)));
 await pg.route('**/*',r=>{const u=r.request().url();
   if(u.includes('three.min.js'))return r.fulfill({path:'/tmp/ex/site/three.min.js',contentType:'application/javascript'});
   if(u.startsWith('http://localhost:8811'))return r.continue();
   return r.fulfill({status:200,body:''});});
 await pg.addInitScript(()=>{localStorage.setItem('meridian-guest','1');localStorage.setItem('meridian-dev','1')});
 await pg.goto('http://localhost:8811/index.html');
 await pg.waitForFunction(()=>window.__dbg,null,{timeout:60000});
 await pg.waitForTimeout(3000);
 await pg.evaluate(async()=>{const T=await window.__dbg('loadThree()');const S0=T.Scene;T.Scene=function(){const s=new S0();window.__sc=s;return s};T.Scene.prototype=S0.prototype;const C0=T.PerspectiveCamera;T.PerspectiveCamera=function(a,b,c,d){const k=new C0(a,b,c,d);window.__cam=k;return k};T.PerspectiveCamera.prototype=C0.prototype});
 const setup=fs.readFileSync('/tmp/ex/setup_'+which+'.js','utf8');
 await pg.evaluate(s=>window.__dbg(s),setup);
 await pg.waitForTimeout(8000);
 const data=await pg.evaluate(()=>{const s=window.__sc;if(!s)return null;s.updateMatrixWorld(true);const out=[];const T=window.THREE;
  const vis=o=>{for(let p=o;p;p=p.parent)if(!p.visible)return false;return true};
  const tex={};const texOf=m=>{if(!m.map||!m.map.image)return null;const id=m.map.uuid;if(!(id in tex)){try{const im=m.map.image;const c=document.createElement('canvas');const k=Math.min(1,256/Math.max(im.width,im.height));c.width=Math.max(1,Math.round(im.width*k));c.height=Math.max(1,Math.round(im.height*k));c.getContext('2d').drawImage(im,0,0,c.width,c.height);tex[id]={w:c.width,h:c.height,rx:m.map.repeat.x,ry:m.map.repeat.y,url:c.toDataURL('image/png')}}catch(e){tex[id]=null}}return id};
  s.traverse(o=>{if(!o.isMesh||!vis(o))return;const g=o.geometry;if(!g)return;
   const mats0=Array.isArray(o.material)?o.material:[o.material];
   if(o.isInstancedMesh){const M=new T.Matrix4(),W=new T.Matrix4(),C=new T.Color();for(let i=0;i<o.count;i++){o.getMatrixAt(i,M);W.multiplyMatrices(o.matrixWorld,M);const P=new T.Vector3(),Q=new T.Quaternion(),S=new T.Vector3();W.decompose(P,Q,S);const m=mats0[0];let col=m.color?m.color.getHex():0xffffff;if(o.instanceColor){o.getColorAt(i,C);col=C.getHex()}
     if(!g.boundingBox)g.computeBoundingBox();const bb=g.boundingBox;out.push({t:g.type,p:g.parameters||null,pos:[P.x,P.y,P.z],q:[Q.x,Q.y,Q.z,Q.w],s:[S.x,S.y,S.z],bb:[bb.min.x,bb.min.y,bb.min.z,bb.max.x,bb.max.y,bb.max.z],c:col,op:m.transparent?m.opacity:1,e:m.emissive?m.emissive.getHex():0,ei:m.emissiveIntensity||0,met:m.metalness||0,map:!!m.map,tx:texOf(m),mt:m.type})}return}
   const P=new T.Vector3(),Q=new T.Quaternion(),S=new T.Vector3();o.matrixWorld.decompose(P,Q,S);
   let mats=Array.isArray(o.material)?o.material:[o.material];const m=mats[0]||{};
   if(!g.boundingBox)g.computeBoundingBox();const bb=g.boundingBox;
   out.push({t:g.type,p:g.parameters||null,pos:[P.x,P.y,P.z],q:[Q.x,Q.y,Q.z,Q.w],s:[S.x,S.y,S.z],
    bb:bb?[bb.min.x,bb.min.y,bb.min.z,bb.max.x,bb.max.y,bb.max.z]:null,
    c:m.color?m.color.getHex():0xffffff,op:m.transparent?m.opacity:1,e:m.emissive?m.emissive.getHex():0,ei:m.emissiveIntensity||0,met:m.metalness||0,map:!!m.map,tx:texOf(m),mt:m.type,side:m.side,mats:mats0.length>1?mats0.map(x=>[x.color?x.color.getHex():0xffffff,texOf(x)]):null})});
  return {n:out.length,cam:window.__cam?[window.__cam.position.x,window.__cam.position.y,window.__cam.position.z]:null,bg:s.background&&s.background.getHex?s.background.getHex():null,meshes:out,tex}});
 fs.writeFileSync('/tmp/ex/out/'+which+'.json',JSON.stringify(data));
 await pg.screenshot({path:'/tmp/ex/out/'+which+'.png'});
 console.log(which,data&&data.n);
 await b.close();
})();
