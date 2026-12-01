const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');
const nodes=new Map(),sent=[],listeners=new Map(),draws=[];
const node=id=>{if(!nodes.has(id))nodes.set(id,{value:({printMargin:'1',copies:'2',densityInput:'2',widthInput:'240',heightInput:'96'})[id]||'',add(){},addEventListener(){},dispatchEvent(){},focus(){},showModal(){},close(){},style:{}});return nodes.get(id);};
const parent={postMessage:message=>sent.push(message)};
const editor={setRenderedLabel(){},getDocument:()=>({data:{width:240,height:96,payload:[]}}),getPrintDocument:()=>({data:{width:240,height:96,rotate:90,payload:[{type:'text',value:'test'}]}}),loadDocument(){}};
const sandbox={console,Option:class{},Event:class{},location:{origin:'http://home'},parent,localStorage:{getItem:()=>null,setItem(){}},window:{labelEditor:editor,LabelGeometry:require('../editor/geometry.js'),addEventListener:(type,fn)=>listeners.set(type,fn)},setTimeout(){},clearTimeout(){},document:{getElementById:node,createElement:()=>({getContext:()=>({getImageData:()=>({data:new Uint8ClampedArray([100,100,100,255,200,200,200,255])}),putImageData(p){assert.deepEqual([...p.data],[0,0,0,255,255,255,255,255]);},translate(){},rotate(){},fillRect(){},drawImage:(...args)=>draws.push(args)}),toDataURL:()=> 'data:image/png;base64,rendered'})},Image:class{constructor(){this.naturalWidth=96;this.naturalHeight=240;}set src(value){queueMicrotask(()=>this.onload());}}};
vm.createContext(sandbox);vm.runInContext(fs.readFileSync(__dirname+'/../editor/bridge.js','utf8'),sandbox);
(async()=>{
 node('print').onclick();
 const render=sent.at(-1);assert.equal(render.data.preview,true);assert.equal(render.data.rotate,90);
 await listeners.get('message')({origin:'http://home',source:parent,data:{type:'mono-label-response',id:render.id,preview:true,image:'data:image/png;base64,test'}});
 const print=sent.at(-1);assert.equal(print.data.preview,false);assert.equal(print.data.rotate,0);assert.equal(print.data.width,96);assert.equal(print.data.height,240);assert.equal(print.data.copies,2);
 assert.deepEqual(draws[0].slice(1),[8,20,80,200]);assert.equal(print.data.payload.length,1);
 await listeners.get('message')({origin:'http://home',source:parent,data:{type:'mono-label-response',id:print.id}});
 assert.equal(node('print').disabled,false);assert.equal(node('status').textContent,'Print sent successfully.');console.log('Print margin applied once; final raster orientation and copies preserved.');
})();
