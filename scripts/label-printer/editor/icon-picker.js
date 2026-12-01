/* Local MDI catalog: loaded only when the picker is opened. */
(() => {
  const dialog=document.getElementById('iconDialog');
  const search=document.getElementById('iconSearch');
  const grid=document.getElementById('iconResults');
  const status=document.getElementById('iconCount');
  const more=document.getElementById('moreIcons');
  let catalog,loading,choose,matches=[],limit=72;
  async function load(){
    loading ||= fetch('icons/catalog.json').then(response=>{if(!response.ok)throw Error('Cannot load the icon catalog.');return response.json();});
    return catalog ||= await loading;
  }
  function render(){
    const query=search.value.toLowerCase().replace(/^mdi:/,'').trim().replaceAll(' ','-');
    matches=Object.keys(catalog).filter(name=>name.includes(query));
    grid.replaceChildren();
    for(const name of matches.slice(0,limit)){
      const button=document.createElement('button');button.type='button';button.title=`mdi:${name}`;button.setAttribute('aria-label',name.replaceAll('-',' '));
      const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('aria-hidden','true');
      for(const d of catalog[name]){const path=document.createElementNS(svg.namespaceURI,'path');path.setAttribute('d',d);svg.append(path);}
      const label=document.createElement('span');label.textContent=name;button.append(svg,label);
      button.onclick=()=>{choose(name,catalog[name].join(' '));dialog.close();};grid.append(button);
    }
    status.textContent=`${matches.length.toLocaleString()} icons · showing ${Math.min(limit,matches.length)}`;
    more.hidden=matches.length<=limit;
  }
  search.oninput=()=>{limit=72;if(catalog)render();};
  more.onclick=()=>{limit+=72;render();};
  document.getElementById('closeIcons').onclick=()=>dialog.close();
  window.labelIconPicker={open:async callback=>{
    choose=callback;dialog.showModal();status.textContent='loading local icons…';
    try{await load();limit=72;render();search.focus();}catch(error){status.textContent=error.message;loading=null;}
  }};
})();
