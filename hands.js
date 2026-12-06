/* Hand tracking do GILLA (câmera + MediaPipe). O jogo lê window.NBH.p = "lx,ly,lp,rx,ry,rp"
   x,y = posição da mão (-1..1, como um analógico) · p = 1 quando está beliscando. */
(function(){
  const NBH = window.NBH = {p:'', on:false};
  const U='https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14';
  let vid=null, lm=null, run=0, busy=false, last=-1, seen=0, pin=[0,0], sm=[[0,0],[0,0]], box=null;
  const C=[[.3,.66],[.7,.66]], RX=.2, RY=.24;   // centro e alcance de cada mão na imagem

  function ui(show){
    if(!box){box=document.createElement('div');
      box.style.cssText='position:fixed;left:8px;bottom:8px;width:150px;height:112px;z-index:9;border:2px solid #7dff9b;border-radius:10px;overflow:hidden;pointer-events:none;opacity:.8;display:none;background:#000';
      document.body.appendChild(box)}
    if(show&&vid){vid.style.cssText='width:100%;height:100%;object-fit:cover';box.innerHTML='';box.appendChild(vid)}
    box.style.display=show?'block':'none'}

  function update(r,now){
    const n=r&&r.landmarks?r.landmarks.length:0;
    if(!n){ if(now-seen>250)NBH.p=''; return }
    seen=now;
    const hs=[];
    for(let i=0;i<n;i++){const L=r.landmarks[i];
      const x=(L[0].x+L[5].x+L[9].x+L[13].x+L[17].x)/5, y=(L[0].y+L[5].y+L[9].y+L[13].y+L[17].y)/5;
      const size=Math.hypot(L[0].x-L[9].x,L[0].y-L[9].y)||.1, d=Math.hypot(L[4].x-L[8].x,L[4].y-L[8].y)/size;
      hs.push({x,y,d})}
    hs.sort((a,b)=>a.x-b.x);
    const out=[0,0,0,0,0,0], slot=n==1?[hs[0].x<.5?0:1]:[0,1];
    hs.slice(0,2).forEach((h,k)=>{const s=slot[k];
      let vx=(h.x-C[s][0])/RX, vy=(h.y-C[s][1])/RY, m=Math.hypot(vx,vy); if(m>1){vx/=m;vy/=m}
      sm[s][0]+=(vx-sm[s][0])*.6; sm[s][1]+=(vy-sm[s][1])*.6;
      pin[s]=pin[s]?(h.d<.55?1:0):(h.d<.35?1:0);
      out[s*3]=sm[s][0].toFixed(3); out[s*3+1]=sm[s][1].toFixed(3); out[s*3+2]=pin[s]});
    NBH.p=out.join(',')}

  function loop(){
    if(!run)return;
    const now=performance.now();
    if(vid.readyState>=2&&vid.currentTime!==last&&now-(loop.t||0)>=33){loop.t=now;last=vid.currentTime;try{update(lm.detectForVideo(vid,now),now)}catch(e){}}
    vid.requestVideoFrameCallback?vid.requestVideoFrameCallback(loop):requestAnimationFrame(loop)}

  window.NBH_start=async function(){
    if(run||busy)return; busy=true;
    try{
      vid=document.createElement('video');vid.muted=true;vid.setAttribute('playsinline','');
      vid.srcObject=await navigator.mediaDevices.getUserMedia({video:{facingMode:'environment',width:{ideal:320},height:{ideal:240},frameRate:{ideal:60,min:30}},audio:false});
      await vid.play();
      if(!lm){const M=await import(U+'/vision_bundle.mjs'),F=await M.FilesetResolver.forVisionTasks(U+'/wasm');
        for(const d of['GPU','CPU']){try{lm=await M.HandLandmarker.createFromOptions(F,{baseOptions:{modelAssetPath:'https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task',delegate:d},runningMode:'VIDEO',numHands:2});break}catch(e){}}}
      if(!lm)throw Error('modelo não carregou');
      run=1;NBH.on=true;ui(true);loop()
    }catch(e){console.warn('hand tracking:',e);NBH_stop()}
    busy=false};

  /* Giroscópio pelo navegador (rad/s já no sentido da tela: x = cima/baixo, y = lados) */
  let G=null;
  window.addEventListener('devicemotion',e=>{const r=e.rotationRate;if(!r||r.alpha==null)return;
    const k=Math.PI/180,dx=(r.beta||0)*k,dy=(r.gamma||0)*k,dz=(r.alpha||0)*k;
    const a=((screen.orientation&&screen.orientation.angle)||window.orientation||0)%360,A=(a+360)%360;
    G=A==90?[-dy,dx,dz]:A==270?[dy,-dx,dz]:A==180?[-dx,-dy,dz]:[dx,dy,dz]});
  window.NBH_g=()=>G?G.map(v=>v.toFixed(4)).join(','):'';
  window.NBH_stop=function(){run=0;NBH.on=false;NBH.p='';const s=vid&&vid.srcObject;s&&s.getTracks().forEach(t=>t.stop());ui(false)};
})();
