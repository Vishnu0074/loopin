(()=> {
  const API='https://loopin-api-xuaf.onrender.com/api/catalog/installation/';
  const $=id=>document.getElementById(id);
  const count=value=>{
    const n=Number(value)||0;
    return n.toLocaleString()+' downloads';
  };
  async function load(){
    const apk=$('apkDownload'),ide=$('ideDownload');
    try{
      const response=await fetch(API,{headers:{Accept:'application/json'},cache:'no-store'});
      if(!response.ok)throw new Error('Installation details unavailable');
      const data=await response.json();
      $('apkDownloads').textContent=count(data.apk_downloads);
      $('ideDownloads').textContent=count(data.ide_downloads);
      if(data.apk_available&&data.apk_url){
        apk.href='https://loopin-api-xuaf.onrender.com/api/catalog/installation/download/apk/';
        apk.removeAttribute('aria-disabled');
        apk.classList.remove('is-disabled');
        apk.innerHTML='Download latest APK <span>↗</span>';
        $('apkStatus').textContent='Latest Android build is available';
      }else{
        apk.removeAttribute('href');
        apk.setAttribute('aria-disabled','true');
        apk.classList.add('is-disabled');
        apk.textContent='APK not available yet';
        $('apkStatus').textContent='The next Android package has not been published yet.';
      }
      if(data.ide_url){
        ide.href='https://loopin-api-xuaf.onrender.com/api/catalog/installation/download/ide/';
        ide.removeAttribute('aria-disabled');
        $('ideStatus').textContent='VSIX package available';
      }else{
        ide.removeAttribute('href');
        ide.setAttribute('aria-disabled','true');
        ide.classList.add('is-disabled');
        $('ideStatus').textContent='Extension package is not configured yet.';
      }
    }catch(error){
      $('apkStatus').textContent='Could not load APK availability. Please try again later.';
      $('ideStatus').textContent='Could not load extension details. Please try again later.';
      apk.setAttribute('aria-disabled','true');
      ide.setAttribute('aria-disabled','true');
      apk.classList.add('is-disabled');
      ide.classList.add('is-disabled');
    }
  }
  load();
})();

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
