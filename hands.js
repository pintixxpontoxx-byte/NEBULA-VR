/* Hand tracking do GILLA (câmera + MediaPipe) — versão otimizada.
   O jogo lê window.NBH: p = "lx,ly,lp,rx,ry,rp" (x,y = -1..1 · p = 1 beliscando), v = contador que sobe a cada mudança de p,
   g = giroscópio "x,y,z". O modelo é carregado e aquecido ANTES (NBH_preload), então abrir a câmera não trava. */
(function(){
  const NBH = window.NBH = {p:'', v:0, g:'', on:false};
  const U='https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.14';
  const MODEL='https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task';
  let vid=null, lm=null, lmP=null, stream=null, run=0, busy=false, wantOn=false, last=-1, seen=0, lt=0;
  let pin=[0,0], sm=[[0,0],[0,0]], box=null, gap=33, cost=0, pre=false;
  const C=[[.3,.66],[.7,.66]], RX=.2, RY=.24;   // centro e alcance de cada mão na imagem
  const idle=f=>('requestIdleCallback' in window)?requestIdleCallback(f,{timeout:4000}):setTimeout(f,1500);
  const setP=s=>{if(s!==NBH.p){NBH.p=s;NBH.v++}};
  const VID={video:{facingMode:'environment',width:{ideal:320},height:{ideal:240},frameRate:{ideal:30,max:30}},audio:false};
  const kill=s=>{s&&s.getTracks().forEach(t=>t.stop())};

  function ui(show){
    if(!box){box=document.createElement('div');
      box.style.cssText='position:fixed;left:8px;bottom:8px;width:150px;height:112px;z-index:9;border:2px solid #7dff9b;border-radius:10px;overflow:hidden;pointer-events:none;opacity:.8;display:none;background:#000';
      document.body.appendChild(box)}
    if(show&&vid){vid.style.cssText='width:100%;height:100%;object-fit:cover';box.textContent='';box.appendChild(vid)}
    box.style.display=show?'block':'none'}

  /* carrega o modelo uma vez só e já "aquece" (compila shaders/WASM) com um quadro falso */
  function load(){
    if(lmP)return lmP;
    lmP=(async()=>{
      const M=await import(U+'/vision_bundle.mjs'), F=await M.FilesetResolver.forVisionTasks(U+'/wasm');
      let m=null;
      for(const d of['GPU','CPU']){try{m=await M.HandLandmarker.createFromOptions(F,{baseOptions:{modelAssetPath:MODEL,delegate:d},runningMode:'VIDEO',numHands:2});break}catch(e){}}
      if(!m)throw Error('modelo não carregou');
      const c=document.createElement('canvas');c.width=320;c.height=240;const x=c.getContext('2d');x.fillStyle='#808080';x.fillRect(0,0,320,240);
      try{m.detectForVideo(c,performance.now());m.detectForVideo(c,performance.now()+40)}catch(e){}
      lm=m;return m})().catch(e=>{lmP=null;throw e});
    return lmP}

  /* chamado pelo jogo quando o controle por mãos é escolhido (no menu, não durante a partida) */
  window.NBH_preload=function(){
    if(pre)return;pre=true;
    idle(()=>{
      load().catch(e=>console.warn('hand tracking:',e));
      const ask=()=>navigator.mediaDevices.getUserMedia(VID).then(kill).catch(()=>{});   // só pede a permissão agora
      try{navigator.permissions.query({name:'camera'}).then(r=>{if(r.state!=='granted')ask()},ask)}catch(e){ask()}
    })};

  window.NBH_release=function(){window.NBH_stop();pre=false;try{lm&&lm.close()}catch(e){}lm=null;lmP=null};

  function update(r,now){
    const n=r&&r.landmarks?r.landmarks.length:0;
    if(!n){ if(now-seen>250)setP(''); return }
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
    setP(out.join(','))}

  function loop(){
    if(!run)return;
    const now=performance.now();
    if(!document.hidden&&vid.readyState>=2&&vid.currentTime!==last&&now-lt>=gap-4){
      lt=now;last=vid.currentTime;
      try{const r=lm.detectForVideo(vid,now);
        cost=cost*.8+(performance.now()-now)*.2;
        gap=cost>14?50:cost>9?40:33;          // aparelho lento: detecta menos vezes em vez de travar o jogo
        update(r,now)}catch(e){}}
    vid.requestVideoFrameCallback?vid.requestVideoFrameCallback(loop):requestAnimationFrame(loop)}

  window.NBH_start=async function(){
    if(run||busy)return; busy=true; wantOn=true;
    const sP=navigator.mediaDevices.getUserMedia(VID);   // câmera e modelo abrem ao mesmo tempo
    try{
      const [s]=await Promise.all([sP,load()]);
      if(!wantOn){kill(s);busy=false;return}
      stream=s;vid=document.createElement('video');vid.muted=true;vid.setAttribute('playsinline','');vid.srcObject=s;
      await vid.play();
      if(!wantOn){kill(s);busy=false;return}
      sm=[[0,0],[0,0]];pin=[0,0];last=-1;lt=0;cost=0;gap=33;
      run=1;NBH.on=true;ui(true);loop()
    }catch(e){console.warn('hand tracking:',e);sP.then(kill,()=>{});window.NBH_stop()}
    busy=false};

  /* Giroscópio pelo navegador (rad/s já no sentido da tela: x = cima/baixo, y = lados) */
  window.addEventListener('devicemotion',e=>{const r=e.rotationRate;if(!r||r.alpha==null)return;
    const k=Math.PI/180,dx=(r.beta||0)*k,dy=(r.gamma||0)*k,dz=(r.alpha||0)*k;
    const a=((screen.orientation&&screen.orientation.angle)||window.orientation||0)%360,A=(a+360)%360;
    const G=A==90?[-dy,dx,dz]:A==270?[dy,-dx,dz]:A==180?[-dx,-dy,dz]:[dx,dy,dz];
    NBH.g=G[0].toFixed(4)+','+G[1].toFixed(4)+','+G[2].toFixed(4)});
  window.NBH_g=()=>NBH.g;
  window.NBH_stop=function(){wantOn=false;run=0;NBH.on=false;setP('');kill(stream||(vid&&vid.srcObject));stream=null;if(vid)vid.srcObject=null;ui(false)};
})();
