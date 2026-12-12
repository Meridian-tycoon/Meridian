const fs=require('fs');let geo;
const echarts={registerMap:(n,g)=>{geo=g}};
globalThis.echarts=echarts;new Function(fs.readFileSync(process.argv[2],'utf8'))();
function decodePolygon(coordinate,encodeOffsets,encodeScale){const result=[];let prevX=encodeOffsets[0],prevY=encodeOffsets[1];for(let i=0;i<coordinate.length;i+=2){let x=coordinate.charCodeAt(i)-64,y=coordinate.charCodeAt(i+1)-64;x=(x>>1)^(-(x&1));y=(y>>1)^(-(y&1));x+=prevX;y+=prevY;prevX=x;prevY=y;result.push([x/encodeScale,y/encodeScale]);}return result}
const out=[];
for(const f of geo.features){const g=f.geometry;const scale=geo.UTF8Scale||1024;
 const polys=g.type==='Polygon'?[g.coordinates]:g.coordinates;const offs=g.type==='Polygon'?[g.encodeOffsets]:g.encodeOffsets;
 polys.forEach((p,pi)=>p.forEach((ring,ri)=>{const r=geo.UTF8Encoding?decodePolygon(ring,offs[pi][ri],scale):ring;out.push(r)}))}
fs.writeFileSync('rings.json',JSON.stringify(out));console.log(geo.features.length,out.length,!!geo.UTF8Encoding);
