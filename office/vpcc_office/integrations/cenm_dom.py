"""Read-only CENM DOM operations, derived from the existing legacy workers."""

LOGIN = r"""
const visible=e=>e&&e.getClientRects().length&&!e.disabled;
const user=document.getElementById('ctl00_ContentPlaceHolder1_MA_NSD');
const pass=document.getElementById('ctl00_ContentPlaceHolder1_pas')||document.querySelector('input[type=password]');
const button=document.getElementById('ctl00_ContentPlaceHolder1_log');
if(!visible(user)||!visible(pass)||!visible(button))return null;
for(const [el,val] of [[user,arguments[0]],[pass,arguments[1]]]){
 Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(el,val);
 el.dispatchEvent(new Event('input',{bubbles:true}));el.dispatchEvent(new Event('change',{bubbles:true}));
}
return button;
"""

TRACK_REQUESTS = r"""
if(!window.__vpccRead){const s=window.__vpccRead={pending:0,last:Date.now(),started:0};
 const send=XMLHttpRequest.prototype.send;XMLHttpRequest.prototype.send=function(...args){
 s.pending++;s.started++;s.last=Date.now();let done=false;
 const finish=()=>{if(!done){done=true;s.pending--;s.last=Date.now()}};
 this.addEventListener('loadend',finish,{once:true});try{return send.apply(this,args)}catch(e){finish();throw e}
 };}
return true;
"""

IDLE = "return document.readyState==='complete' && (!window.__vpccRead || (window.__vpccRead.pending===0 && Date.now()-window.__vpccRead.last>700));"

SET_DATE = r"""
const ids=['ctl00_ContentPlaceHolder1_NGAYD','ctl00_ContentPlaceHolder1_NGAYC'];
const inputs=ids.map(id=>document.getElementById(id));if(inputs.some(e=>!e))return false;
for(const el of inputs)Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(el,arguments[0]);
for(const el of inputs){for(const type of ['input','change'])el.dispatchEvent(new Event(type,{bubbles:true}));}
inputs[1].dispatchEvent(new Event('blur'));return true;
"""

READ_DATE = "return ['ctl00_ContentPlaceHolder1_NGAYD','ctl00_ContentPlaceHolder1_NGAYC'].map(id=>document.getElementById(id)?.value||'');"

LIST = r"""
const prefix='ctl00_ContentPlaceHolder1_GR_lke', grid=document.getElementById(prefix);
if(!grid)return null;
const text=e=>(e?.querySelector('input,select')?.value??e?.textContent??'').replace(/\u00a0/g,' ').trim();
const rows=[...grid.querySelectorAll('tr[hang]')].map(row=>{
 const fields=Object.fromEntries([...row.querySelectorAll('[cot]')].map(c=>[c.getAttribute('cot').toLowerCase(),text(c)]));
 return {id:fields.so_id||'',number:fields.so_hs||'',scc:fields.so_cc||'',
 date:fields.ngay_cc||fields.ngay_hs||fields.ngay||'',
 name:fields.ten_kh||fields.ten_khach||fields.ten_khach_hang||fields.ho_ten||fields.ten||fields.nd||fields.noi_dung||'',
 search_text:Object.values(fields).join(' | ')};
}).filter(r=>/^\d+$/.test(r.id)&&Number(r.id)>0&&r.number);
const input=document.getElementById(prefix+'_slide_an'), total=document.getElementById(prefix+'_slide_trang');
return {page:Number(input?.value)||1,total:Number(text(total))||(rows.length?1:0),rows};
"""

PAGE = r"""
const el=document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_an');
if(!el)return false;el.value=String(arguments[0]);el.dispatchEvent(new Event('change',{bubbles:true}));return true;
"""

SELECT_DOSSIER = r"""
const grid=document.getElementById('ctl00_ContentPlaceHolder1_GR_lke');
const rows=[...(grid?.querySelectorAll('tr[hang]')||[])].filter(r=>(r.querySelector('[cot=so_id]')?.textContent||'').trim()===arguments[0]);
if(rows.length!==1)throw Error('Dossier unavailable');return rows[0].querySelector('[cot=so_hs]');
"""

ATTACHMENTS = r"""
if(String(window.b_so_id)!==arguments[0])return null;
const grid=document.getElementById('ctl00_ContentPlaceHolder1_GR_fi');if(!grid)return null;
const rows=[...grid.querySelectorAll('tr[hang]')].filter(r=>r.getClientRects().length);
const field=(r,k)=>{const c=r.querySelector('[cot="'+k+'"]');return(c?.querySelector('input,select')?.value??c?.textContent??'').trim()};
return rows.map(r=>({id:field(r,'id_file'),name:field(r,'ten'),type:field(r,'loai')})).filter(r=>r.id&&r.name);
"""

SELECT_ATTACHMENT = r"""
const [dossier,file]=arguments;
if(String(window.b_so_id)!==dossier)throw Error('Dossier changed');
const grid=document.getElementById('ctl00_ContentPlaceHolder1_GR_fi');
const field=(r,k)=>{const c=r.querySelector('[cot="'+k+'"]');return(c?.querySelector('input,select')?.value??c?.textContent??'').trim()};
const rows=[...(grid?.querySelectorAll('tr[hang]')||[])].filter(r=>field(r,'id_file')===file.id&&field(r,'ten')===file.name&&field(r,'loai')===file.type);
if(rows.length!==1)throw Error('Attachment ambiguous');rows[0].cells[0].click();
if(typeof GridX_Fas_layGtriA!=='function')throw Error('Selection not verifiable');
const selected=k=>String(GridX_Fas_layGtriA(grid.id,k)??'').trim();
if(selected('id_file')!==file.id||selected('ten')!==file.name||selected('loai')!==file.type)throw Error('Attachment changed');
return true;
"""

VIEW_BUTTON = r"""
const norm=s=>String(s||'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/\s+/g,' ').trim();
const controls=[...document.querySelectorAll('button,input[type=button],input[type=submit],a')];
const buttons=controls.filter(e=>e.getClientRects().length&&!e.disabled&&[e.value,e.textContent,e.title].some(s=>norm(s)==='xem file'));
if(buttons.length!==1)throw Error('View button ambiguous');return buttons[0];
"""
