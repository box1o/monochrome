// Exercise the actual editor geometry/serialization without a browser dependency.
const assert=require('node:assert/strict');
const fs=require('node:fs');const vm=require('node:vm');
const root=__dirname+'/../editor/';
const nodes=new Map();
const context=new Proxy({measureText:()=>({width:10}),getTransform:()=>({})},{get:(o,k)=>o[k]||(()=>{})});
function node(id){if(!nodes.has(id))nodes.set(id,{value:id==='rotateSelect'?'90':id==='densityInput'?'2':'white',style:{},clientWidth:800,clientHeight:400,classList:{add(){},remove(){}},addEventListener(){},getContext:()=>context,append(){},appendChild(){},replaceChildren(){},querySelector(){return null},add(){},setAttribute(){}});return nodes.get(id);}
const sandbox={console,Event:class{},Option:class{},window:{addEventListener(){},dispatchEvent(){}},document:{addEventListener(){},getElementById:node,querySelector:()=>node('h1'),createTextNode:text=>text,createElement:()=>node(Math.random())},getComputedStyle:()=>({getPropertyValue:()=>''}),fetch:()=>Promise.reject(),Image:class{},Path2D:class{},alert(){}};
sandbox.window.LabelGeometry=require('../editor/geometry.js');
node('printMargin').value='0';
vm.createContext(sandbox);
for(const f of ['vendor/schema.js','profile.js'])vm.runInContext(fs.readFileSync(root+f,'utf8'),sandbox);
let src=fs.readFileSync(root+'vendor/core.js','utf8');
src=src.replace('  window.labelEditor = {','  window.audit={drawFittedText,getBBox,anchorOffset,appendPayloadYaml,setElements:value=>{elements=value;},getElements:()=>elements,addElement};\n  window.labelEditor = {');
src=src.slice(0,src.indexOf('  // === INIT ==='))+'})();';
vm.runInContext(src,sandbox);
const a=sandbox.window.audit;
assert.deepEqual(JSON.parse(JSON.stringify(a.anchorOffset('mm',32,32))),{ox:-16,oy:-16});
assert.deepEqual(JSON.parse(JSON.stringify(a.getBBox({type:'icon',props:{x:20,y:30,size:32,anchor:'lt'}}))),{x:20,y:30,w:32,h:32});
const yaml=a.appendPayloadYaml({type:'text_fit',props:{x:8,y:8,width:224,height:80,value:'quote " and\nnewline',font:'ppb.ttf',size:28,align:'center',valign:'middle'}},4);
assert.match(yaml,/align: "center"/);assert.match(yaml,/valign: "middle"/);assert.match(yaml,/font: "ppb.ttf"/);assert.match(yaml,/value: "quote \\" and\\nnewline"/);
// A small label must not receive an 80px image/icon outside its 96px height.
for(const type of ['icon','circle','text_fit','dlimg']){a.setElements([]);a.addElement(type);const bb=a.getBBox(a.getElements()[0]);assert.ok(bb.x>=0&&bb.y>=0&&bb.x+bb.w<=240&&bb.y+bb.h<=96,JSON.stringify({type,bb}));}
console.log('Geometry and explicit renderer serialization checks passed.');

// Ink metrics include bearings; center the visible ink, not the font advance/line box.
const draws=[];const target={measureText:()=>({actualBoundingBoxLeft:2,actualBoundingBoxRight:38,actualBoundingBoxAscent:15,actualBoundingBoxDescent:5}),fillText:(...args)=>draws.push(args)};
assert.equal(a.drawFittedText(target,{value:'test',x:8,y:8,width:224,height:80,size:28,align:'center',valign:'middle'}),true);
assert.deepEqual(draws[0],['test',102,53]);
assert.equal(draws[0][1]-2+40/2,120);assert.equal(draws[0][2]-15+20/2,48);
assert.equal(a.drawFittedText(target,{value:'test',x:0,y:0,width:10,height:10,size:8,min_size:8}),false);

const fit=require('../editor/geometry.js').fit;
for(const [w,h] of [[240,96],[96,240],[400,96]]){const box=fit(w,h,8);assert.ok(box.x>=8&&box.y>=8);assert.ok(box.x+box.width<=w-8+1e-8);assert.ok(box.y+box.height<=h-8+1e-8);assert.equal(box.width/box.height,w/h);}
assert.equal(fit(240,96,0).scale,1);
