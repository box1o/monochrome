window.ImagespecEditorProfile = {
  id: 'marklife', title: 'label editor', action: 'marklife.print',
  editorVersion: '1', defaultFont: 'ppb.ttf',
  fontDefaultKeys: ['text', 'multiline', 'new_multiline', 'text_fit'],
  qrDefaultData: 'label', excludeElements: [], multilineDelimiterRequired: false,
  canvas: {mode: 'freeform', rotationAffectsCanvas: false, defaultWidth: 240, defaultHeight: 96},
  yaml: {emitWidthHeight: true, emitDensity: true},
  toolbar: [
    {type:'text',icon:'format-text',label:'text'}, {type:'text_fit',icon:'text-box-edit-outline',label:'fit text'},
    {type:'new_multiline',icon:'format-text',label:'multiline'}, {type:'icon',icon:'shape-outline',label:'icon'},
    {type:'dlimg',icon:'image-outline',label:'image URL'}, {type:'qrcode',icon:'qrcode',label:'QR code'},
    {type:'barcode',icon:'barcode',label:'barcode'}, {type:'line',icon:'minus',label:'line'},
    {type:'rectangle',icon:'rectangle-outline',label:'rectangle'}, {type:'circle',icon:'circle-outline',label:'circle'}
  ]
};
