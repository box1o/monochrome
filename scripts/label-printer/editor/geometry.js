/* One scale/offset calculation for the layout and final printer raster. */
(function(root){
  const fit=(width,height,margin)=>{
    if(![width,height,margin].every(Number.isFinite)||width<=0||height<=0||margin<0||2*margin>=Math.min(width,height))throw Error('Print margin is too large for this label.');
    const scale=Math.min((width-2*margin)/width,(height-2*margin)/height);
    return {scale,x:(width-width*scale)/2,y:(height-height*scale)/2,width:width*scale,height:height*scale};
  };
  if(typeof module!=='undefined')module.exports={fit};else root.LabelGeometry={fit};
})(typeof window!=='undefined'?window:this);
