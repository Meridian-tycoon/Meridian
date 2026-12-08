const fs=require('fs'),zlib=require('zlib');global.window={};window.echarts={registerMap:(n,g)=>{window.__WORLD=g}};
(new Function('window','exports','define',fs.readFileSync(__dirname+'/../../vendor/world.js','utf8'))).call(window,window,undefined,undefined);eval(fs.readFileSync(__dirname+'/dec.js','utf8'));
const g=window.__WORLD,sc=g.UTF8Scale||1024,W=4096,H=2048;
const m=new Uint8Array(W*H);
for(const f of g.features){const G=f.geometry,eo=G.encodeOffsets;let polys=G.type==="Polygon"?[G.coordinates.map((r,i)=>decodeRing(r,eo[i],sc))]:G.coordinates.map((p,i)=>p.map((r,j)=>decodeRing(r,eo[i][j],sc)));
 for(const poly of polys){const rings=poly.map(r=>r.map(([lo,la])=>[(lo+180)/360*W,(90-la)/180*H]));let y0=H,y1=0;for(const r of rings)for(const p of r){y0=Math.min(y0,p[1]);y1=Math.max(y1,p[1])}
  for(let y=Math.max(0,Math.floor(y0));y<=Math.min(H-1,Math.ceil(y1));y++){const yc=y+.5,xs=[];for(const r of rings)for(let i=0;i<r.length;i++){const a=r[i],b=r[(i+1)%r.length];if((a[1]<=yc)!==(b[1]<=yc))xs.push(a[0]+(yc-a[1])/(b[1]-a[1])*(b[0]-a[0]))}
   xs.sort((a,b)=>a-b);for(let k=0;k+1<xs.length;k+=2){for(let x=Math.max(0,Math.round(xs[k]));x<Math.min(W,Math.round(xs[k+1]));x++)m[y*W+x]^=255}}}}
for(let y=Math.floor(H*(1-11/180));y<H;y++)m.fill(255,y*W,y*W+W);
function blur(s,r){let a=Float32Array.from(s),t=new Float32Array(W*H);for(let pass=0;pass<3;pass++){for(let y=0;y<H;y++){let acc=0;for(let x=-r;x<=r;x++)acc+=a[y*W+((x+W)%W)];for(let x=0;x<W;x++){t[y*W+x]=acc/(2*r+1);acc+=a[y*W+(x+r+1)%W]-a[y*W+((x-r+W)%W)]}}
 for(let x=0;x<W;x++){let acc=0;for(let y=-r;y<=r;y++)acc+=t[Math.min(H-1,Math.max(0,y))*W+x];for(let y=0;y<H;y++){a[y*W+x]=acc/(2*r+1);acc+=t[Math.min(H-1,y+r+1)*W+x]-t[Math.max(0,y-r)*W+x]}}}return a}
function png(name,d){const raw=Buffer.alloc((W+1)*H);for(let y=0;y<H;y++){raw[y*(W+1)]=0;for(let x=0;x<W;x++)raw[y*(W+1)+1+x]=Math.round(d[y*W+x])}
 const crc=b=>{let c,t=[];for(let n=0;n<256;n++){c=n;for(let k=0;k<8;k++)c=c&1?0xedb88320^(c>>>1):c>>>1;t[n]=c>>>0}c=0xffffffff;for(const v of b)c=t[(c^v)&255]^(c>>>8);return(c^0xffffffff)>>>0};
 const ch=(ty,da)=>{const l=Buffer.alloc(4);l.writeUInt32BE(da.length);const td=Buffer.concat([Buffer.from(ty),da]);const c=Buffer.alloc(4);c.writeUInt32BE(crc(td));return Buffer.concat([l,td,c])};
 const ih=Buffer.alloc(13);ih.writeUInt32BE(W,0);ih.writeUInt32BE(H,4);ih[8]=8;ih[9]=0;
 fs.writeFileSync(name,Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),ch('IHDR',ih),ch('IDAT',zlib.deflateSync(raw)),ch('IEND',Buffer.alloc(0))]))}
png('mask.png',m);png('coast.png',blur(m,14));png('inland.png',blur(m,60));console.log('ok')
