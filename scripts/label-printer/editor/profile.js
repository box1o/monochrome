window.ImagespecEditorProfile = {
  id: 'marklife', title: 'label editor', action: 'marklife.print',
  editorVersion: '1', defaultFont: 'ppb.ttf',
  fontDefaultKeys: ['text', 'multiline', 'new_multiline', 'text_fit'],
  qrDefaultData: 'label', excludeElements: [], multilineDelimiterRequired: false,
  canvas: {mode: 'freeform', rotationAffectsCanvas: false, defaultWidth: 240, defaultHeight: 96},
  yaml: {emitWidthHeight: true, emitDensity: true},
  toolbar: [
    {type:'text',label:'text'}, {type:'text_fit',label:'fit text'},
    {type:'new_multiline',label:'multiline'}, {type:'icon',label:'icon'},
    {type:'dlimg',label:'image URL'}, {type:'qrcode',label:'QR code'},
    {type:'barcode',label:'barcode'}, {type:'line',label:'line'},
    {type:'rectangle',label:'rectangle'}, {type:'circle',label:'circle'}
  ]
};
