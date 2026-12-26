const root=document.documentElement;
const reduced=window.matchMedia('(prefers-reduced-motion: reduce)').matches;
const touchDevice=window.matchMedia('(hover: none), (pointer: coarse)').matches;
// Keep Lenis for desktop, but use native mobile scrolling so touch swipes retain
// the browser's natural momentum after the finger leaves the screen.
const lenis=(!reduced&&!touchDevice&&typeof window.Lenis==='function')?new window.Lenis({autoRaf:true,anchors:true,lerp:.075,smoothWheel:true}):null;

const observer=new IntersectionObserver(entries=>entries.forEach(e=>{if(!e.isIntersecting)return;e.target.classList.add('is-visible','letters-visible');observer.unobserve(e.target)}),{threshold:.12,rootMargin:'0px 0px -8% 0px'});
document.querySelectorAll('.reveal,.reveal-scale').forEach(el=>observer.observe(el));root.classList.add('motion-ready');

const cursor=document.querySelector('.cursor');if(cursor&&!touchDevice&&!reduced){window.addEventListener('pointermove',e=>{cursor.style.transform=`translate3d(${e.clientX-280}px,${e.clientY-280}px,0)`;cursor.classList.add('is-active')},{passive:true});document.addEventListener('pointerleave',()=>cursor.classList.remove('is-active'));}
const dots=[...document.querySelectorAll('.progress-dots i')],scenes=[...document.querySelectorAll('[data-scene]')];
const sceneObserver=new IntersectionObserver(entries=>entries.forEach(e=>{if(!e.isIntersecting)return;const i=scenes.indexOf(e.target);dots.forEach((d,n)=>d.classList.toggle('active',n===i))}),{threshold:.45});scenes.forEach(s=>sceneObserver.observe(s));


const $=id=>document.getElementById(id);
const API_BASE='https://loopin-api-xuaf.onrender.com/api',WS_URL='wss://loopin-api-xuaf.onrender.com/ws/player/';/* API is explicit so a static/proxy HTML 404 cannot be parsed as JSON */
/*(location.protocol==='https:'?'wss':'ws')+'://'+location.host+'/ws/player/';
*/
const liveAudio=$('liveAudio');
function readHomeAppSyncPreference(){try{const saved=localStorage.getItem('loopin_web_app_sync');return saved===null?true:saved==='1'}catch{return true}}
let homeAppSyncEnabled=readHomeAppSyncPreference();
function renderHomeAppSync(){const b=$('homeAppSyncToggle'),s=$('homeSyncStatus');if(!b)return;b.classList.toggle('is-on',homeAppSyncEnabled);b.classList.toggle('is-off',!homeAppSyncEnabled);b.setAttribute('aria-checked',String(homeAppSyncEnabled));const label=b.querySelector('span');if(label)label.textContent=homeAppSyncEnabled?'ON':'OFF';if(s)s.textContent=homeAppSyncEnabled?'The player page follows playback from the app.':'The player page plays independently from the app.'}
function toggleHomeAppSync(){homeAppSyncEnabled=!homeAppSyncEnabled;try{localStorage.setItem('loopin_web_app_sync',homeAppSyncEnabled?'1':'0')}catch{}renderHomeAppSync()}

let accessToken=localStorage.getItem('loopin_access_token'),refreshToken=localStorage.getItem('loopin_refresh_token'),socket=null,reconnectTimer=null,playerState=null,lyricLines=[],lyricIndex=-1,lyricsTrackId=null,lyricsRequest=0,installationLoaded=false;
function fmt(ms){const s=Math.max(0,Math.floor((Number(ms)||0)/1000));return Math.floor(s/60)+':'+String(s%60).padStart(2,'0')}
function saveTokens(d){accessToken=d.access;refreshToken=d.refresh;localStorage.setItem('loopin_access_token',accessToken);localStorage.setItem('loopin_refresh_token',refreshToken)}
function clearSession(){accessToken=refreshToken=null;localStorage.removeItem('loopin_access_token');localStorage.removeItem('loopin_refresh_token');if(socket){socket.onclose=null;socket.close();socket=null}setAuthUI(null)}
function tokenExpiresSoon(token,margin=60000){try{const payload=JSON.parse(atob(token.split('.')[1].replace(/-/g,'+').replace(/_/g,'/')));return !payload.exp||payload.exp*1000-Date.now()<margin}catch{return true}}
async function refreshAccessToken(){if(!refreshToken)return false;try{const rr=await fetch(API_BASE+'/auth/token/refresh/',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({refresh:refreshToken})});if(!rr.ok)return false;saveTokens(await rr.json());return true}catch{return false}}
async function api(path,options={}){const headers={'Content-Type':'application/json',...(options.headers||{})};if(accessToken&&tokenExpiresSoon(accessToken))await refreshAccessToken();if(accessToken)headers.Authorization='Bearer '+accessToken;let r=await fetch(API_BASE+path,{...options,headers});if(r.status===401&&refreshToken&&await refreshAccessToken()){headers.Authorization='Bearer '+accessToken;r=await fetch(API_BASE+path,{...options,headers})}return r}
function setAuthUI(user){const b=$('authButton');if(!b)return;b.textContent=user?'Sign out':'Sign in';b.dataset.user=user?.email||''}
function openAuth(){$('authTitle').textContent='Sign in';$('authSubmit').textContent='Sign in';$('authError').textContent='';$('authModal').hidden=false}
function closeAuth(){$('authModal').hidden=true}
async function submitAuth(e){e.preventDefault();const email=$('authEmail').value.trim(),password=$('authPassword').value;try{const r=await api('/auth/login/',{method:'POST',body:JSON.stringify({email,password})});const type=r.headers.get('content-type')||'';const d=type.includes('application/json')?await r.json():{};if(!r.ok)throw Error(d.detail||Object.values(d).flat?.()[0]||`Authentication failed (${r.status}). API returned ${type||'non-JSON response'}.`);saveTokens(d);setAuthUI(d.user||{email});closeAuth();connectSocket()}catch(err){$('authError').textContent=err.message}}
async function connectSocket(){if(!accessToken)return;if(socket&&socket.readyState<=1)return;if(tokenExpiresSoon(accessToken))await refreshAccessToken();if(!accessToken)return;socket=new WebSocket(WS_URL+'?token='+encodeURIComponent(accessToken));$('socketState').textContent='CONNECTING';socket.onopen=()=>{ $('socketState').textContent='LIVE';$('previewStatus').textContent='Realtime connection active';socket.send(JSON.stringify({action:'subscribe'}))};socket.onmessage=e=>{try{handleSocket(JSON.parse(e.data))}catch{}};socket.onerror=()=>{$('socketState').textContent='ERROR'};socket.onclose=()=>{$('socketState').textContent='OFFLINE';if(accessToken){clearTimeout(reconnectTimer);reconnectTimer=setTimeout(()=>void connectSocket(),2500)}}}
let homeLiked=false,homeLikeTrackId=null;
function renderHomeLike(){const b=$('homeLike');if(b){b.textContent=homeLiked?'♥ Liked':'♡ Like';b.classList.toggle('is-liked',homeLiked)}}
async function loadHomeLike(){const t=playerState?.track||{};if(!t.id||String(homeLikeTrackId)===String(t.id))return;homeLikeTrackId=t.id;try{const r=await api('/listening/likes/');if(!r.ok)return;const d=await r.json();homeLiked=(d.likes||[]).some(x=>String(x.song_id)===String(t.id));renderHomeLike()}catch{}}
async function toggleHomeLike(){const t=playerState?.track||{};if(!t.id)return;if(!accessToken){openAuth('login');return}const next=!homeLiked;homeLiked=next;renderHomeLike();try{const r=await api('/listening/likes/',{method:'POST',body:JSON.stringify({song_id:t.id,title:t.title,artist:t.artist,album:t.album||'',image_url:t.image_url||''})});if(!r.ok)throw Error();const d=await r.json();homeLiked=d.liked===true;renderHomeLike()}catch{homeLiked=!next;renderHomeLike()}}
async function loadHomeLyrics(){const t=playerState?.track||{};const box=$('homeCurrentLyrics');if(!box||!t.id||!t.title||!t.artist)return;if(String(lyricsTrackId)===String(t.id)&&(lyricLines.length||box.dataset.loading==='1'))return;lyricsTrackId=t.id;box.dataset.loading='1';try{if(playerState?.lyrics){renderLyrics(playerState.lyrics);return}const q=new URLSearchParams({title:t.title,artist:t.artist,album:t.album||'',duration:String(Math.round((Number(playerState?.duration_ms)||0)/1000))});const r=await api('/listening/lyrics/?'+q.toString());if(!r.ok)throw Error();const d=await r.json();const raw=d.syncedLyrics||d.plainLyrics;if(raw)renderLyrics(raw);else box.innerHTML='<p class="lyrics-empty">Lyrics not available for this track.</p>'}catch{box.innerHTML='<p class="lyrics-empty">Unable to load lyrics right now.</p>'}finally{box.dataset.loading='0'}}
function handleSocket(m){if(m.type==='player_state'){if(Number(m.revision||0)>0&&Number(playerState?.revision||0)>=Number(m.revision))return;playerState={...(playerState||{}),...m};renderPlayer();if(m.lyrics)renderLyrics(m.lyrics)}else if(m.type==='lyrics'){playerState={...(playerState||{}),lyrics:typeof m.lyrics==='string'?m.lyrics:''};renderLyrics(m.lyrics)}else if(m.type==='queue'){playerState={...(playerState||{}),queue:m.queue||[]};renderPlayer()}else if(m.type==='player_command'){if(m.command==='seek')playerState.position_ms=m.position_ms||0}}
function updateMediaSession(){if(!('mediaSession' in navigator)||typeof MediaMetadata==='undefined')return;const t=playerState?.track||{};if(!t.title)return;const artwork=t.image_url||t.imageUrl;try{navigator.mediaSession.metadata=new MediaMetadata({title:t.title,artist:t.artist||'Loopin',album:t.album||'Loopin',artwork:artwork?[{src:artwork,sizes:'512x512',type:'image/jpeg'}]:[]});navigator.mediaSession.playbackState=playerState?.playing?'playing':'paused';const duration=Number(playerState?.duration_ms||0)/1000;const position=Math.max(0,Number(playerState?.position_ms||0)/1000);if(typeof navigator.mediaSession.setPositionState==='function'&&Number.isFinite(duration)&&duration>0&&position<=duration)navigator.mediaSession.setPositionState({duration,position,playbackRate:1})}catch{}} 
async function syncLiveAudio(t){if(!liveAudio||!t?.media_url)return;if(liveAudio.src!==t.media_url){liveAudio.src=t.media_url;liveAudio.load()}if(playerState?.playing){try{await liveAudio.play()}catch{}}else{liveAudio.pause()}updateMediaSession()}
function formatDownloadCount(value){const n=Math.max(0,Number(value)||0);return n.toLocaleString()+' '+(n===1?'download':'downloads')}
async function loadInstallation(){if(installationLoaded)return;installationLoaded=true;const apk=$('apkDownload'),ide=$('ideDownload'),status=$('apkStatus'),apkCount=$('apkDownloads'),ideCount=$('ideDownloads');if(!apk&&!ide)return;try{const r=await api('/catalog/installation/');if(!r.ok)throw Error();const d=await r.json();if(apkCount)apkCount.textContent=formatDownloadCount(d.apk_downloads);if(ideCount)ideCount.textContent=formatDownloadCount(d.ide_downloads);if(ide&&d.ide_url){ide.href=API_BASE+'/catalog/installation/download/ide/';ide.dataset.downloads=String(d.ide_downloads||0)}if(apk&&d.apk_available&&d.apk_url){apk.href=API_BASE+'/catalog/installation/download/apk/';apk.removeAttribute('download');apk.removeAttribute('aria-disabled');apk.classList.remove('is-disabled');apk.dataset.downloads=String(d.apk_downloads||0);if(status)status.textContent='Latest Android APK'}else if(apk){apk.removeAttribute('href');apk.removeAttribute('download');apk.setAttribute('aria-disabled','true');apk.classList.add('is-disabled');if(status)status.textContent='APK is not available yet'}}catch{if(status)status.textContent='Installation details unavailable'}}


function renderPlayer(){const t=playerState?.track||{};$('playerTitle').textContent=t.title||'Nothing playing';$('playerArtist').textContent=t.artist||'Sign in and play a song in Loopin.';if(t.image_url||t.imageUrl)$('playerArt').src=t.image_url||t.imageUrl;$('playerCurrentTime').textContent=fmt(playerState?.position_ms);$('playerDuration').textContent=fmt(playerState?.duration_ms);const pct=playerState?.duration_ms?Math.min(100,(playerState.position_ms||0)/playerState.duration_ms*100):0;$('playerProgress').style.width=pct+'%';$('play').textContent=playerState?.playing?'Ⅱ':'▶';const q=playerState?.queue||[];const i=q.findIndex(x=>String(x.id)===String(t.id));$('nextTrack').textContent=i>=0&&q[i+1]?q[i+1].title:(q[0]?.title||'—');updateActiveLyrics(playerState?.position_ms||0);syncLiveAudio(t);void loadHomeLike();void loadHomeLyrics()}
function parseLyrics(raw){const text=typeof raw==='string'?raw:(raw?.lyrics||'');return text.split(/\r?\n/).filter(Boolean).map(row=>{const m=row.match(/^\[(\d{2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)$/);if(!m)return{time:null,text:row};let ms=(+m[1]*60+ +m[2])*1000;if(m[3])ms+=m[3].length===1?+m[3]*100:m[3].length===2?+m[3]*10:+m[3];return{time:ms,text:m[4]}})}
function renderLyrics(raw){lyricLines=parseLyrics(raw);lyricIndex=-1;const targets=[$('lyricsLines'),$('homeLyricsLines')].filter(Boolean);targets.forEach(box=>{box.innerHTML='';for(const l of lyricLines){const p=document.createElement('p');p.textContent=l.text;box.appendChild(p)}});if($('lyricsTitle'))$('lyricsTitle').textContent=(playerState?.track?.title||'Live lyrics')+' — '+(playerState?.track?.artist||'');updateActiveLyrics(playerState?.position_ms||0)}
function updateActiveLyrics(pos){let idx=-1;for(let i=0;i<lyricLines.length;i++)if(lyricLines[i].time!=null&&lyricLines[i].time<=pos)idx=i;if(idx===lyricIndex)return;lyricIndex=idx;[$('lyricsLines'),$('homeLyricsLines')].filter(Boolean).forEach(box=>[...box.children].forEach((el,i)=>{el.classList.toggle('active',i===idx);el.classList.toggle('past',idx>=0&&i<idx)}));const box=$('homeCurrentLyrics');if(box){box.innerHTML='';if(idx<0){box.innerHTML='<p class="lyrics-empty">Lyrics will appear here when available.</p>'}else{const start=Math.max(0,idx-1),end=Math.min(lyricLines.length,idx+2);for(let i=start;i<end;i++){const p=document.createElement('p');p.textContent=lyricLines[i].text;p.className=i===idx?'active':(i<idx?'past':'next');box.appendChild(p)}}}}
async function sendRealtime(action,extra={}){
  if(!accessToken){openAuth('login');return false}
  if(!socket||socket.readyState!==1){
    connectSocket();
    const started=Date.now();
    while((!socket||socket.readyState!==1)&&Date.now()-started<5000){
      await new Promise(r=>setTimeout(r,50));
    }
  }
  if(socket?.readyState!==1)return false;
  socket.send(JSON.stringify({action,...extra}));
  return true;
}
$('authButton')?.addEventListener('click',()=>accessToken?clearSession():openAuth());
$('authClose')?.addEventListener('click',closeAuth);
$('authForm')?.addEventListener('submit',submitAuth);
$('connectBtn')?.addEventListener('click',connectSocket);
$('homeAppSyncToggle')?.addEventListener('click',toggleHomeAppSync);
renderHomeAppSync();
$('lyricsButton')?.addEventListener('click',()=>{
  $('lyricsPanel').hidden=false;
  $('lyricsTitle').textContent=(playerState?.track?.title||'Nothing playing')+' — '+(playerState?.track?.artist||'');
  if(playerState?.lyrics)renderLyrics(playerState.lyrics);
  updateActiveLyrics(playerState?.position_ms||0);
});
$('lyricsClose')?.addEventListener('click',()=>$('lyricsPanel').hidden=true);
$('prev')?.addEventListener('click',()=>sendRealtime('previous'));
$('next')?.addEventListener('click',()=>sendRealtime('next'));
$('homeLike')?.addEventListener('click',toggleHomeLike);
if('mediaSession' in navigator){const mediaActions={play:()=>sendRealtime('play'),pause:()=>sendRealtime('pause'),next:()=>sendRealtime('next'),previoustrack:()=>sendRealtime('previous'),seekbackward:()=>sendRealtime('seek',{position_ms:Math.max(0,(Number(playerState?.position_ms)||0)-10000)}),seekforward:()=>sendRealtime('seek',{position_ms:Math.min(Number(playerState?.duration_ms)||0,(Number(playerState?.position_ms)||0)+10000)}),seekto:d=>sendRealtime('seek',{position_ms:Math.max(0,Math.round(Number(d.seekTime)||0)*1000)})};for(const [action,handler] of Object.entries(mediaActions)){try{navigator.mediaSession.setActionHandler(action,handler)}catch{}}}
document.addEventListener('keydown',e=>{const tag=(e.target?.tagName||'').toLowerCase();if(tag==='input'||tag==='textarea'||tag==='select'||e.target?.isContentEditable)return;let action=null;if(e.code==='Space'||e.key==='MediaPlayPause'){e.preventDefault();action=playerState?.playing?'pause':'play'}else if(e.key==='MediaTrackNext'||e.key==='ArrowRight'&&e.ctrlKey){e.preventDefault();action='next'}else if(e.key==='MediaTrackPrevious'||e.key==='ArrowLeft'&&e.ctrlKey){e.preventDefault();action='previous'}if(action)void sendRealtime(action)});
$('play')?.addEventListener('click',async()=>{
  const action=playerState?.playing?'pause':'play';
  await sendRealtime(action);
});
setInterval(()=>{if(playerState?.playing){playerState.position_ms=(Number(playerState.position_ms)||0)+1000;renderPlayer()}},1000);
async function restoreSession(){if(!accessToken&&!refreshToken){setAuthUI(null);return}
  try{
    const r=await api('/auth/me/');
    if(r.ok){
      const u=await r.json();
      setAuthUI(u);
      connectSocket();
      return;
    }
    // Do not destroy locally stored credentials on a transient API/network
    // failure. Only clear them after the server explicitly rejects both tokens.
    if(r.status===401){
      const refreshed=await refreshAccessToken();
      if(refreshed){
        const retry=await api('/auth/me/');
        if(retry.ok){const u=await retry.json();setAuthUI(u);connectSocket();return}
      }
      clearSession();
      return;
    }
    setAuthUI({email:'Signed in'});
    connectSocket();
  }catch{
    // Keep local credentials across refreshes/server cold starts.
    setAuthUI({email:'Signed in'});
    connectSocket();
  }
}restoreSession();loadInstallation();


// First-visit product disclaimer.
(()=>{
  const modal=document.getElementById('disclaimerModal');
  const continueButton=document.getElementById('disclaimerContinue');
  if(!modal||!continueButton)return;
  const storageKey='loopin_disclaimer_ack_v1';
  let acknowledged=false;
  try{acknowledged=localStorage.getItem(storageKey)==='1'}catch{}
  if(acknowledged)return;
  modal.hidden=false;
  document.body.classList.add('disclaimer-open');
  continueButton.focus({preventScroll:true});
  const close=()=>{
    modal.hidden=true;
    document.body.classList.remove('disclaimer-open');
    try{localStorage.setItem(storageKey,'1')}catch{}
  };
  continueButton.addEventListener('click',close,{once:true});
  modal.addEventListener('click',event=>{if(event.target===modal)close()});
  document.addEventListener('keydown',event=>{if(event.key==='Escape'&&!modal.hidden)close()});
})();
