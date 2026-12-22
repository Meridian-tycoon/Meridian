/* Military unit models (data/mil/*.glb, built in Blender by roblox/tools/blender/export_units.py; bomber and battleship by
   tools/mil/build_units.py, not shown at the base yet, so not loaded).
   Same pattern as parts/supermarket.js: GLTFLoader from three r128 examples, loaded once.
   milLoad(T) resolves once all models are in (failures are skipped, so milGet returns null for that unit).
   milGet(key) returns a fresh clone of a unit, or null. Optional accent tint for materials named "Paint*". */
const MIL_KEYS=["infantry","armored","helicopter","jet"];
const MIL={};
function milLoad(T){
  if(MIL.ready)return MIL.ready;
  const ld=T.GLTFLoader?Promise.resolve():new Promise((res,rej)=>{const s=document.createElement("script");s.src="https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/loaders/GLTFLoader.js";s.onload=res;s.onerror=rej;document.head.appendChild(s)});
  const one=k=>new Promise(res=>{const L=new T.GLTFLoader();L.load("data/mil/"+k+".glb?v=2",gl=>{const o=gl.scene;
    o.traverse(m=>{if(!m.isMesh)return;const mm=m.material;if(mm&&mm.color)mm.color.convertLinearToSRGB();if(mm&&mm.emissive)mm.emissive.convertLinearToSRGB()});
    MIL[k]=o;res()},undefined,()=>res())});
  MIL.ready=ld.then(()=>Promise.all(MIL_KEYS.map(one))).then(()=>{MIL.T=T;return MIL},()=>{MIL.T=T;return MIL});
  return MIL.ready;
}
function milGet(key,accent){
  const src=MIL[key];if(!src||!MIL.T)return null;
  const o=src.clone();
  if(accent!=null){const T=MIL.T,c=new T.Color(accent);o.traverse(m=>{if(!m.isMesh||!m.material||!/^paint/i.test(m.material.name))return;m.material=m.material.clone();m.material.color.copy(c)})}
  return o;
}
