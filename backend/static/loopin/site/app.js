(function(){
const API='https://loopin-api.vishnusajan71.workers.dev/api',WS=(location.protocol==='https:'?'wss':'ws')+'://'+location.host+'/ws/player/';
let token=localStorage.getItem('loopin_access_token'),refresh=localStorage.getItem('loopin_refresh_token'),ws,state=null;
const $=s=>document.querySelector(s);
function save(d){token=d.access;refresh=d.refresh||refresh;localStorage.setItem('loopin_access_token',token);localStorage.setItem('loopin_refresh_token',refresh||'')}
async function api(path,opts={}){const headers={'Content-Type':'application/json',...(opts.headers||{})};if(token)headers.Authorization='Bearer '+token;let r=await fetch(API+path,{...opts,headers});if(r.status===401&&refresh){const rr=await fetch(API+'/auth/token/refresh/',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({refresh})});if(rr.ok){save(await rr.json());headers.Authorization='Bearer '+token;r=await fetch(API+path,{...opts,headers})}}return r}
function authUI(){const b=$('#authButton');if(!b)return;b.textContent=token?'Sign out':'Sign in';if(b.dataset.bound==='1')return;b.dataset.bound='1';b.addEventListener('click',()=>token?logout():location.href='/login/')}
async function refreshAccessToken(){if(!refresh)return false;try{const r=await fetch(API+'/auth/token/refresh/',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({refresh})});if(!r.ok)return false;save(await r.json());return true}catch{return false}}
async function restoreSession(){
  if(!token&&!refresh){authUI();return false}
  try{
    const r=await api('/auth/me/');
    if(r.ok){authUI();return true}
    if(r.status===401&&await refreshAccessToken()){
      const retry=await api('/auth/me/');
      if(retry.ok){authUI();return true}
    }
    // Keep locally stored credentials through transient API failures.
    authUI();
    return !!token;
  }catch{
    authUI();
    return !!token;
  }
}
function logout(){token=null;refresh=null;localStorage.removeItem('loopin_access_token');localStorage.removeItem('loopin_refresh_token');ws?.close();location.reload()}
function connect(){if(!token||ws?.readyState===1||ws?.readyState===0)return;ws=new WebSocket(WS+'?token='+encodeURIComponent(token));ws.onmessage=e=>{try{const next=JSON.parse(e.data);if(next?.type==='player_state'&&Number(next.revision||0)>0&&Number(state?.revision||0)>=Number(next.revision))return;state=next;window.dispatchEvent(new CustomEvent('loopin:state',{detail:state}))}catch{}};ws.onopen=()=>ws.send(JSON.stringify({action:'subscribe'}))}
function waitForSocket(timeout=5000){
  return new Promise(resolve=>{
    if(ws?.readyState===1){resolve(true);return}
    const started=Date.now();
    const tick=()=>{
      if(ws?.readyState===1){resolve(true);return}
      if(Date.now()-started>=timeout){resolve(false);return}
      setTimeout(tick,50);
    };
    connect();
    tick();
  });
}
async function sendState(nextState){
  if(!token){location.href='/login/';return false;}
  if(!(await waitForSocket()))return false;
  ws.send(JSON.stringify({action:'state',state:nextState}));
  return true;
}
async function send(action,extra={}){
  if(!token){location.href='/login/';return false;}
  if(!(await waitForSocket()))return false;
  ws.send(JSON.stringify({action,...extra}));
  return true;
}
async function apiFetch(path,opts={}){const headers={'Content-Type':'application/json',...(opts.headers||{})};if(token)headers.Authorization='Bearer '+token;let r=await fetch(path.startsWith('http')?path:API+path,{...opts,headers});if(r.status===401&&refresh){const rr=await fetch(API+'/auth/token/refresh/',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({refresh})});if(rr.ok){save(await rr.json());headers.Authorization='Bearer '+token;r=await fetch(path.startsWith('http')?path:API+path,{...opts,headers})}}return r}
function apiUrl(path){return path.startsWith('http')?path:API+path}
window.Loopin={api,apiFetch,apiUrl,connect,send,sendState,getState:()=>state,authUI};
authUI();
void restoreSession().finally(()=>{authUI();connect();});
})();