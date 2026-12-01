/* Local adapter for the upstream imagespec editor. No tokens or Bluetooth here. */
(() => {
  'use strict';
  const byId = id => document.getElementById(id);
  const editor = window.labelEditor;
  const draftKey = 'mono-label-editor-draft-v1';
  const presets = [[12,20],[12,30],[12,40],[12,50],[12,60],[14,30],[14,40],[14,50],[15,30],[15,40],[15,50]];
  for (const [width,length] of presets) {
    byId('preset').add(new Option(`${width} × ${length} mm`,`${width},${length}`));
  }
  byId('preset').add(new Option('custom cartridge','custom'));
  byId('preset').value = '12,30';
  let busy = false, saveTimer, currentRequest = 0, pending, phase, renderTimer, lastLayout, ready=false;
  try{const margin=Number(localStorage.getItem('mono-label-margin'));if(localStorage.getItem('mono-label-margin')!==null&&margin>=0&&margin<=3)byId('printMargin').value=margin;}catch{}
  byId('printMargin').addEventListener('change',()=>{try{localStorage.setItem('mono-label-margin',byId('printMargin').value);}catch{}});
  const message = text => { byId('status').textContent = text; };
  function syncSize() {
    const doc = editor.getDocument();
    const width = Math.round(doc.data.height / 8 * 10) / 10;
    const length = Math.round(doc.data.width / 8 * 10) / 10;
    byId('widthMm').value = width;
    byId('lengthMm').value = length;
    byId('preset').value = presets.some(p => p[0] === width && p[1] === length) ? `${width},${length}` : 'custom';
  }
  function resize(width,length) {
    if (!Number.isFinite(width) || !Number.isFinite(length) || width < 6 || width > 48 || length < 10 || length > 200) {
      message('Use 6–48 mm width and 10–200 mm length; match the loaded cartridge.');
      return;
    }
    for (const [id,value] of [['widthInput',Math.round(length*8)],['heightInput',Math.round(width*8)]]) {
      byId(id).value = value;
      byId(id).dispatchEvent(new Event('change'));
    }
    syncSize();
    message('Size updated. Check that existing elements fit inside the label.');
  }
  byId('preset').addEventListener('change', () => {
    if (byId('preset').value !== 'custom') resize(...byId('preset').value.split(',').map(Number));
  });
  for (const id of ['widthMm','lengthMm']) byId(id).addEventListener('change', () => resize(Number(byId('widthMm').value),Number(byId('lengthMm').value)));
  function scheduleRender(){
    if(!ready)return;
    const key=JSON.stringify(editor.getDocument())+byId('printMargin').value;
    if(key===lastLayout)return;
    lastLayout=key;editor.setRenderedLabel(null);clearTimeout(renderTimer);
    renderTimer=setTimeout(()=>{if(busy){lastLayout=null;scheduleRender();return;}request(true,true);},650);
  }
  window.addEventListener('artwork-loaded',()=>{lastLayout=null;scheduleRender();});
  byId('printMargin').addEventListener('change',scheduleRender);
  window.addEventListener('layout-changed', () => {
    scheduleRender();
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => {
      try { localStorage.setItem(draftKey,JSON.stringify({...editor.getDocument(),editor:{margin:Number(byId('printMargin').value)}})); } catch { /* Export remains available if storage is full. */ }
    }, 400);
  });
  byId('uploadImage').onclick = () => byId('imageFile').click();
  async function addArtwork(file){
    if(file.size>5*1024*1024)throw Error('Choose an image smaller than 5 MB.');
    let blob=file;
    if(file.type==='image/svg+xml'||file.name?.toLowerCase().endsWith('.svg'))blob=await window.labelSvgToPng(await file.text());
    else if(!['image/png','image/jpeg','image/webp'].includes(file.type))throw Error('Choose a PNG, JPEG, WebP or SVG.');
    const image=await createImageBitmap(blob);
    const scale=Math.min(1,512/Math.max(image.width,image.height));
    const canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(image.width*scale));canvas.height=Math.max(1,Math.round(image.height*scale));
    const ctx=canvas.getContext('2d');ctx.drawImage(image,0,0,canvas.width,canvas.height);image.close();
    const fit=Math.min(1,(Number(byId('widthInput').value)-16)/canvas.width,Math.min(64,Number(byId('heightInput').value)-16)/canvas.height);
    editor.addImage(canvas.toDataURL('image/png'),Math.max(1,Math.round(canvas.width*fit)),Math.max(1,Math.round(canvas.height*fit)));
    message('Artwork added. Drag to position; resize and rotate in properties.');
  }
  byId('imageFile').onchange=async event=>{
    try{const file=event.target.files[0];if(file)await addArtwork(file);}catch(error){message(error.message);}finally{event.target.value='';}
  };
  byId('pasteSvg').onclick=()=>{byId('svgError').textContent='';byId('svgDialog').showModal();byId('svgSource').focus();};
  byId('closeSvg').onclick=()=>byId('svgDialog').close();
  byId('addSvg').onclick=async()=>{
    byId('addSvg').disabled=true;
    try{const blob=await window.labelSvgToPng(byId('svgSource').value);await addArtwork(blob);byId('svgDialog').close();}catch(error){byId('svgError').textContent=error.message;}finally{byId('addSvg').disabled=false;}
  };
  function download(name,text) {
    const url = URL.createObjectURL(new Blob([text],{type:'application/json'}));
    const link = document.createElement('a'); link.href=url; link.download=name; link.click(); setTimeout(()=>URL.revokeObjectURL(url),1000);
  }
  byId('editText').onclick = () => editor.editText();
  byId('centerSelected').onclick = () => {try {editor.centerSelected(); message('Element centered on label.');} catch(error){message(error.message);}};
  byId('saveLayout').onclick = () => download('label-layout.json',JSON.stringify({...editor.getDocument(),editor:{margin:Number(byId('printMargin').value)}},null,2));
  byId('openLayout').onclick = () => byId('layoutFile').click();
  byId('layoutFile').onchange = async event => {
    try {
      const file=event.target.files[0]; if(!file)return;
      if(file.size>1024*1024)throw Error('Layout must be smaller than 1 MB.');
      const doc=JSON.parse(await file.text());
      if(!doc.data || !Array.isArray(doc.data.payload))throw Error('Invalid label layout.');
      if(Number.isFinite(doc.editor?.margin)&&doc.editor.margin>=0&&doc.editor.margin<=3)byId('printMargin').value=doc.editor.margin;
      editor.loadDocument(doc); syncSize(); message('Layout loaded.');
    } catch(error) {message(error.message);}
    event.target.value='';
  };
  function request(preview,automatic=false) {
    if(busy)return;
    try {
      const data=editor.getPrintDocument().data;
      if(!Array.isArray(data.payload)||!data.payload.length)throw Error('Add text, an icon or an image first.');
      data.copies=Number(byId('copies').value); data.density=Number(byId('densityInput').value); data.paper_type='gap'; data.preview=true;
      const margin=Number(byId('printMargin').value)*8;
      window.LabelGeometry.fit(data.width,data.height,margin);
      pending={preview,automatic,rotation:data.rotate||0,layout:lastLayout,margin,copies:data.copies,density:data.density};phase='render';
      busy=true; byId('print').disabled=byId('preview').disabled=true;
      message(preview?'Rendering exact print preview…':'Printing…');
      parent.postMessage({type:'mono-label-request',id:++currentRequest,data},location.origin);
    } catch(error) {message(error.message);}
  }
  byId('print').onclick=()=>request(false);
  byId('preview').onclick=()=>request(true);
  byId('closePreview').onclick=()=>byId('previewDialog').close();
  window.addEventListener('message',async event=>{
    if(event.origin!==location.origin||event.source!==parent)return;
    const msg=event.data;
    if(msg?.type==='mono-label-theme') {
      for(const [key,value] of Object.entries(msg.values))document.documentElement.style.setProperty(key,value);
      return;
    }
    if(msg?.type!=='mono-label-response'||msg.id!==currentRequest)return;
    const finish=()=>{busy=false;byId('print').disabled=byId('preview').disabled=false;};
    if(msg.error){finish();message(msg.error);return;}
    if(phase==='print'){finish();message('Print sent successfully.');return;}
    try{
      if(!msg.image?.startsWith('data:image/png;base64,'))throw Error('The printer renderer returned no image.');
      const image=new Image();await new Promise((resolve,reject)=>{image.onload=resolve;image.onerror=()=>reject(Error('Cannot decode print preview.'));image.src=msg.image;});
      const canvas=document.createElement('canvas');canvas.width=image.naturalWidth;canvas.height=image.naturalHeight;
      const fit=window.LabelGeometry.fit(canvas.width,canvas.height,pending.margin);
      const ctx=canvas.getContext('2d');ctx.fillStyle='white';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(image,fit.x,fit.y,fit.width,fit.height);
      // Produce the same explicit 1-bit pixels for canvas, preview and printer.
      const pixels=ctx.getImageData(0,0,canvas.width,canvas.height);
      for(let i=0;i<pixels.data.length;i+=4){const level=.2126*pixels.data[i]+.7152*pixels.data[i+1]+.0722*pixels.data[i+2];const value=level>=160?255:0;pixels.data[i]=pixels.data[i+1]=pixels.data[i+2]=value;pixels.data[i+3]=255;}
      ctx.putImageData(pixels,0,0);
      const raster=canvas.toDataURL('image/png');
      const upright=document.createElement('canvas');
      const rotated=pending.rotation===90||pending.rotation===270;
      upright.width=rotated?canvas.height:canvas.width;upright.height=rotated?canvas.width:canvas.height;
      const drawing=upright.getContext('2d');drawing.translate(upright.width/2,upright.height/2);drawing.rotate(-pending.rotation*Math.PI/180);drawing.drawImage(canvas,-canvas.width/2,-canvas.height/2);
      if(pending.layout===lastLayout)editor.setRenderedLabel(upright);
      if(pending.preview){if(!pending.automatic){byId('previewImage').src=raster;byId('previewDialog').showModal();}finish();message('Canvas matches the print preview.');}

      else{
        phase='print';message('Printing fitted label…');
        parent.postMessage({type:'mono-label-request',id:++currentRequest,data:{width:canvas.width,height:canvas.height,rotate:0,copies:pending.copies,density:pending.density,paper_type:'gap',preview:false,payload:[{type:'dlimg',url:raster,x:0,y:0,xsize:canvas.width,ysize:canvas.height,mode:'stretch'}]}},location.origin);
      }
    }catch(error){finish();message(error.message);}

  });
  try {
    const saved=localStorage.getItem(draftKey);
    if(saved){const doc=JSON.parse(saved);if(Number.isFinite(doc.editor?.margin)&&doc.editor.margin>=0&&doc.editor.margin<=3)byId('printMargin').value=doc.editor.margin;editor.loadDocument(doc);}
    else editor.loadDocument({action:'marklife.print',data:{width:240,height:96,rotate:90,density:2,payload:[{type:'text_fit',value:'home assistant',font:'ppb.ttf',x:8,y:8,width:224,height:80,align:'center',valign:'middle',size:28,min_size:10}]}});
  } catch { message('Could not restore the previous draft.'); }
  syncSize();
  ready=true;scheduleRender();
  parent.postMessage({type:'mono-label-ready'},location.origin);
})();
