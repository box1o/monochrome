/* Decode static SVG in an image context; never insert supplied markup into the page. */
(() => {
  const tags=new Set(['svg','g','path','rect','circle','ellipse','line','polyline','polygon','text','tspan','defs','clipPath','mask','linearGradient','radialGradient','stop','title','desc']);
  const attributes=new Set(['xmlns','viewBox','width','height','x','y','x1','x2','y1','y2','cx','cy','r','rx','ry','d','points','fill','fill-rule','fill-opacity','stroke','stroke-width','stroke-linecap','stroke-linejoin','stroke-miterlimit','stroke-dasharray','stroke-dashoffset','stroke-opacity','opacity','transform','id','clip-path','clip-rule','mask','offset','stop-color','stop-opacity','gradientUnits','gradientTransform','fx','fy','font-size','font-family','font-weight','text-anchor','dominant-baseline','color','preserveAspectRatio','version']);
  window.labelSvgToPng=async source=>{
    if(source.length>256*1024)throw Error('SVG must be smaller than 256 KB.');
    if(/<!DOCTYPE|<!ENTITY/i.test(source))throw Error('SVG document declarations are not supported.');
    let doc=new DOMParser().parseFromString(source,'image/svg+xml');
    let root=doc.documentElement;
    if(root.localName==='svg'&&!root.namespaceURI){root.setAttribute('xmlns','http://www.w3.org/2000/svg');doc=new DOMParser().parseFromString(new XMLSerializer().serializeToString(root),'image/svg+xml');root=doc.documentElement;}
    if(root.localName!=='svg'||doc.querySelector('parsererror'))throw Error('Paste a complete, valid <svg> element.');
    for(const el of [root,...root.querySelectorAll('*')]){
      if(!tags.has(el.localName)||el.namespaceURI!=='http://www.w3.org/2000/svg')throw Error('Only static SVG paths, shapes and text are supported.');
      // Common SVG exports use presentation styles instead of attributes.
      if(el.hasAttribute('style')){
        const styles=el.getAttribute('style').split(';').map(part=>part.trim()).filter(Boolean);
        for(const declaration of styles){const colon=declaration.indexOf(':');if(colon<1)throw Error('Invalid SVG style.');const key=declaration.slice(0,colon).trim(),value=declaration.slice(colon+1).trim();if(!['fill','fill-rule','fill-opacity','stroke','stroke-width','stroke-linecap','stroke-linejoin','stroke-opacity','opacity','font-size','font-family','font-weight','text-anchor','color'].includes(key))throw Error('Unsupported SVG style: '+key);el.setAttribute(key,value);}
        el.removeAttribute('style');
      }
      for(const attr of [...el.attributes]){
        if(attr.name==='xmlns')continue;
        if(!attributes.has(attr.name)||/javascript:|data:|https?:|\/\//i.test(attr.value)||(/url\(/i.test(attr.value)&&!/^url\(#[\w-]+\)$/.test(attr.value)))throw Error('SVG contains unsupported styles, links or active content. Use a plain SVG export.');
      }
    }
    const box=(root.getAttribute('viewBox')||'').trim().split(/[ ,]+/).map(Number);
    let width=Number.parseFloat(root.getAttribute('width')),height=Number.parseFloat(root.getAttribute('height'));
    if(box.length===4&&box.every(Number.isFinite)){width=box[2];height=box[3];}
    if(!(width>0&&height>0)||Math.max(width,height)>100000)throw Error('SVG needs a valid viewBox or width and height.');
    const scale=512/Math.max(width,height);
    const canvas=document.createElement('canvas');canvas.width=Math.max(1,Math.round(width*scale));canvas.height=Math.max(1,Math.round(height*scale));
    root.setAttribute('width',canvas.width);root.setAttribute('height',canvas.height);root.setAttribute('color','black');
    const url=URL.createObjectURL(new Blob([new XMLSerializer().serializeToString(root)],{type:'image/svg+xml'}));
    try{
      const image=new Image();await new Promise((resolve,reject)=>{image.onload=resolve;image.onerror=()=>reject(Error('Cannot render this SVG.'));image.src=url;});
      const ctx=canvas.getContext('2d');ctx.drawImage(image,0,0,canvas.width,canvas.height);
      return await new Promise(resolve=>canvas.toBlob(resolve,'image/png'));
    }finally{URL.revokeObjectURL(url);}
  };
})();
