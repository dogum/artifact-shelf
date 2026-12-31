// What the page does: starts either build, passes on touches and keys, plays the sound, shows the source.
const $=i=>document.getElementById(i),box=$('case'),web=$('web'),ctx=web.getContext('2d');
let F=null,pc=null,pcReady=false,mode='',line='',on=true,active=false,raf=0,lastStep=0;
// the programs are stored in this page as text: gzipped, then base64
const unpack=async id=>{const b=Uint8Array.from(atob($(id).textContent.trim()),c=>c.charCodeAt(0));return new Response(new Blob([b]).stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer()};
const heard=b=>{if(b!==10){line+=String.fromCharCode(b);return}
  const m=line.match(/^fps (\d+) .*draw (\d+)/);if(m)$('rate').textContent=(+m[1])+' frames a second, each worked out in '+(m[2]/1000).toFixed(1)+' ms';line=''};

// sound: Fortran fills a ring of 8192 frames; this queues each new piece to play exactly after the last
let ac=null,t0=0,queued=0;const RATE=22050,N=8192,LATE=0.03;
const played=()=>ac&&ac.state==='running'?Math.max(0,Math.floor((ac.currentTime-t0)*RATE)):0;
function sound(){
  if(!ac||ac.state!=='running')return;
  const now=played(),head=now+((F.web_head()-now)&(N-1));
  if(queued<now||queued>head)queued=now+Math.min(200,head-now);
  const n=head-queued;if(n<=0||n>N/2)return;
  const b=ac.createBuffer(2,n,RATE),l=b.getChannelData(0),r=b.getChannelData(1),m=new Int16Array(F.memory.buffer,F.web_tape(),N*2);
  for(let i=0,k=queued&(N-1);i<n;i++,k=(k+1)&(N-1)){l[i]=m[2*k]/32768;r[i]=m[2*k+1]/32768}
  const s=ac.createBufferSource();s.buffer=b;s.connect(ac.destination);s.start(t0+queued/RATE+LATE);queued=head;
}
const paint=()=>ctx.putImageData(new ImageData(new Uint8ClampedArray(F.memory.buffer,F.web_screen(),640*960*4),640,960),0,0);
function loop(t){raf=requestAnimationFrame(loop);if(t-lastStep<14)return;lastStep=t;F.web_step();paint();sound()}
const start=()=>{if(!raf&&F&&mode==='web'&&on&&!document.hidden){raf=requestAnimationFrame(loop);ac?.resume()}},stop=()=>{cancelAnimationFrame(raf);raf=0;ac?.suspend()};
async function boot(){
  $('power').disabled=true;
  try{ac??=new(self.AudioContext||self.webkitAudioContext)({sampleRate:RATE});ac.resume()}catch{ac=null}
  try{
    const b=await unpack('browser-build'),d=()=>new Date();
    const {instance}=await WebAssembly.instantiate(b,{env:{js_now:()=>performance.now(),js_clock:i=>i===0?d().getUTCHours():i===1?d().getUTCMinutes():d().getUTCSeconds(),js_card:()=>played()&(N-1),js_log:heard}});
    F=instance.exports;
  }catch(e){$('wait').textContent='This browser can’t run it. A current version of Chrome, Edge, Firefox or Safari can.';$('power').disabled=false;return}
  if(ac){t0=ac.currentTime;queued=0}mode='web';active=true;F.web_start();paint();
  web.style.visibility='visible';$('cover').style.display='none';$('rate').textContent='Starting up';setTimeout(start,1900);$('power').disabled=false;
}
$('power').onclick=boot;

// the real kernel, on a pretend PC
const back=async()=>{pcReady=false;mode='';const old=pc;pc=null;$('screen').style.visibility='hidden';await old.destroy();$('bare').textContent='Boot the kernel';$('note').textContent='';
  if(F){mode='web';web.style.visibility='visible';if(ac){t0=ac.currentTime;queued=0}start()}else{$('cover').style.display='';$('rate').textContent='Powered off'}box.scrollIntoView({block:'nearest',behavior:'smooth'})};
$('bare').onclick=async()=>{
  $('bare').disabled=true;
  try{
    if(pc)await back();
    else{
      $('note').textContent='Building the pretend PC';
      if(!self.V86){const e=document.createElement('script');e.text=new TextDecoder().decode(await unpack('pc-script'));document.head.append(e)}
      const [w,b,g,k]=await Promise.all(['pc-engine','pc-bios','pc-vga','kernel'].map(unpack));
      stop();mode='pc';pcReady=false;
      pc=new V86({wasm_fn:env=>WebAssembly.instantiate(w,env).then(r=>r.instance.exports),memory_size:64<<20,vga_memory_size:8<<20,screen_container:$('screen'),bios:{buffer:b},vga_bios:{buffer:g},multiboot:{buffer:k},autostart:true,disable_mouse:true});
      pc.add_listener('emulator-ready',()=>{pcReady=true;pc.keyboard_set_enabled(active);setTimeout(rest,300)});pc.add_listener('serial0-output-byte',heard);
      web.style.visibility='hidden';$('screen').style.visibility='visible';$('cover').style.display='none';active=true;
      $('note').textContent='Booted on the screen above.';$('bare').textContent='Go back to the browser build';$('rate').textContent='Starting up';box.scrollIntoView({block:'nearest',behavior:'smooth'});
    }
  }catch(e){console.error(e);$('note').textContent='The pretend PC didn’t start in this browser.'}
  $('bare').disabled=false;
};

const send=(s,e)=>{const r=box.getBoundingClientRect(),x=Math.max(0,Math.min(319,Math.floor((e.clientX-r.left)/r.width*320))),y=Math.max(0,Math.min(479,Math.floor((e.clientY-r.top)/r.height*480)));
  if(mode==='web')F.web_touch(s,x,y);else if(pcReady)pc.serial0_send(String.fromCharCode(s===0?128:s===1?129:130,x>>7,x&127,y>>7,y&127))};
let id=null;
box.onpointerdown=e=>{if(!mode)return;e.preventDefault();if(id!==null)return;id=e.pointerId;try{box.setPointerCapture(id)}catch{}ac?.resume();send(1,e)};
box.onpointermove=e=>{if(e.pointerId===id)send(2,e)};
box.onpointerup=box.onpointercancel=e=>{if(e.pointerId===id){send(0,e);id=null}};
box.oncontextmenu=e=>e.preventDefault();
// Pressing anywhere else takes the keyboard away from the screen. The blur makes this page and the emulated PC let go of keys still held.
addEventListener('pointerdown',e=>{const was=active;active=box.contains(e.target);if(was&&!active)dispatchEvent(new Event('blur'));if(pcReady)pc.keyboard_set_enabled(active)},true);
const K={ArrowLeft:75,ArrowRight:77,KeyA:30,KeyD:32,Digit1:2,Digit2:3,Digit3:4,Escape:1,Space:57,Enter:28};
const held=new Set;
addEventListener('keydown',e=>{if(mode!=='web'||!active||!(e.code in K)||e.target.closest('input,button,pre'))return;e.preventDefault();held.add(e.code);F.web_key(K[e.code],1)});
addEventListener('keyup',e=>{if(held.delete(e.code))F.web_key(K[e.code],0)});
addEventListener('blur',()=>{for(const c of held)F.web_key(K[c],0);held.clear()});
const rest=()=>{const want=on&&!document.hidden;if(mode==='web'){if(want)start();else{stop();$('rate').textContent='Paused while off screen'}}
  if(mode==='pc'&&pcReady)try{if(want!==pc.is_running())want?pc.run():pc.stop()}catch{}};
document.addEventListener('visibilitychange',rest);
const io=new IntersectionObserver(e=>{on=e[0].isIntersecting;if(mode)rest()});io.observe(box);

const L=FILES;
const load=f=>document.getElementById('src-'+f.replace(' ','-')).textContent.trimStart();let cur;
$('tabs').innerHTML=L.map(([f])=>`<button data-f="${f}" aria-pressed="false">${f}</button>`).join('');
function show(f){
  cur=f;document.querySelectorAll('#tabs button').forEach(b=>b.setAttribute('aria-pressed',b.dataset.f===f));
  const [,n,d]=L.find(x=>x[0]===f);$('about').textContent=d+' '+n+' lines.';
  const t=load(f);const k=f.endsWith('.sh')?'#':'!',o=document.createDocumentFragment();
  for(const l of t.split('\n')){const s=l.trimStart(),at=s.startsWith(k)?l.length-s.length:l.lastIndexOf('  '+k+' ');
    if(at<0||(at===0&&s.startsWith('#!')))o.append(l+'\n');else{const e=document.createElement('em');e.textContent=l.slice(at);o.append(l.slice(0,at),e,'\n')}}
  $('src').replaceChildren(o);$('src').scrollTop=0;
}
$('tabs').onclick=e=>{const f=e.target.dataset.f;if(f)show(f)};
$('copy').onclick=async()=>{let ok=1;try{await navigator.clipboard.writeText(load(cur))}catch{ok=0}$('copy').textContent=ok?'Copied':'Copy failed';setTimeout(()=>$('copy').textContent='Copy code',1500)};
show(L[0][0]);
