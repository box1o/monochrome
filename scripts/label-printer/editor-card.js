/* HA session stays in this card; the local editor sends drawing data only. */
class MonoLabelEditor extends HTMLElement {
  constructor(){super();this.attachShadow({mode:'open'});this._receive=this._receive.bind(this);this._busy=false;}
  setConfig(config){
    if(typeof config.device_id!=='string'||!config.device_id)throw Error('device_id is required');
    this._config=config;
    if(this._frame)return;
    const style=document.createElement('style');
    style.textContent=':host{display:block}iframe{display:block;width:100%;height:calc(100dvh - 80px);min-height:620px;border:0;border-radius:var(--ha-card-border-radius,12px)}';
    this._frame=document.createElement('iframe');this._frame.title='label designer';this._frame.src='/local/mono-label-editor/index.html?v=12';
    this.shadowRoot.append(style,this._frame);
  }
  set hass(hass){this._hass=hass;}
  connectedCallback(){window.addEventListener('message',this._receive);}
  disconnectedCallback(){window.removeEventListener('message',this._receive);}
  getCardSize(){return 12;}
  _theme(){
    const css=getComputedStyle(this);
    const mapping={'--bg':'--primary-background-color','--surface':'--card-background-color','--panel':'--secondary-background-color','--accent':'--primary-color','--text':'--primary-text-color','--text2':'--secondary-text-color','--border':'--divider-color','--input-bg':'--secondary-background-color'};
    const values={};for(const [key,variable] of Object.entries(mapping)){const value=css.getPropertyValue(variable).trim();if(value)values[key]=value;}
    this._frame.contentWindow.postMessage({type:'mono-label-theme',values},location.origin);
  }
  async _receive(event){
    if(event.origin!==location.origin||event.source!==this._frame?.contentWindow)return;
    const msg=event.data;
    if(msg?.type==='mono-label-ready'){this._theme();return;}
    if(msg?.type!=='mono-label-request')return;
    const reply=data=>event.source.postMessage({type:'mono-label-response',id:msg.id,...data},event.origin);
    if(this._busy){reply({error:'A printer job is already running.'});return;}
    this._busy=true;
    try{
      const d=msg.data;
      if(!d||!Array.isArray(d.payload)||!d.payload.length||JSON.stringify(d.payload).length>1024*1024)throw Error('Invalid or oversized label layout.');
      for(const key of ['width','height'])if(!Number.isInteger(d[key])||d[key]<8||d[key]>1600)throw Error('Invalid label dimensions.');
      if(![0,90,180,270].includes(d.rotate??0))throw Error('Invalid rotation.');
      if(!Number.isInteger(d.copies)||d.copies<1||d.copies>20||![1,2,3].includes(d.density))throw Error('Invalid copies or density.');
      if(!['white','black'].includes(d.background??'white'))throw Error('Invalid background.');
      const data={background:d.background??'white',payload:d.payload,width:d.width,height:d.height,rotate:d.rotate??0,copies:d.copies,density:d.density,paper_type:'gap',preview:d.preview===true};
      const result=await this._hass.callWS({type:'call_service',domain:'marklife',service:'print',service_data:data,target:{device_id:this._config.device_id},return_response:true});
      reply({preview:data.preview,image:result?.response?.image});
    }catch(error){reply({error:error.message||'Printing failed. Wake the printer and close Marklife, then retry.'});}
    finally{this._busy=false;}
  }
}
if(!customElements.get('mono-label-editor'))customElements.define('mono-label-editor',MonoLabelEditor);
window.customCards=window.customCards||[];
window.customCards.push({type:'mono-label-editor',name:'Label editor',description:'Visual Marklife label layouts via Home Assistant Bluetooth'});
