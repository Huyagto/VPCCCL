function Start-CenmAuditNativeRefreshObservation {
 param([string]$SessionId,[string]$RowId,$Attachment)
 $script:CenmNativeRefreshEnabled=$true
 if($env:CENM_AUDIT_TUNING_FILE -and [IO.File]::Exists($env:CENM_AUDIT_TUNING_FILE)){
  try{$profile=[IO.File]::ReadAllText($env:CENM_AUDIT_TUNING_FILE)|ConvertFrom-Json;if($profile.PSObject.Properties['ReuseNativeRefresh']){$script:CenmNativeRefreshEnabled=[bool]$profile.ReuseNativeRefresh}}catch{}
 }
 if(-not $script:CenmNativeRefreshEnabled){return}
 try{
  $null=Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script=@'
const id=arguments[0], file=arguments[1], activity=window.__cenmActivity;
window.__cenmNativeSigningRefresh=null;
if(String(window.b_so_id)!==id || !file || !activity || activity.pending!==0 ||
   typeof window.XACNHAN_KY_KQ!=='function' || typeof window.pcchs_hs_P_CHUYEN_HANG!=='function' ||
   typeof window.pcchs_hs_P_CHUYEN_HANG_KQ!=='function' || typeof Fas_ChMang!=='function') return false;
const watch={id,file,ack:false,requested:false,completed:false,initiallyIdle:true};
window.__cenmNativeSigningRefresh=watch;
function wrap(name,handler){
 const original=window[name];if(original.__cenmSigningRefreshObserver)return;
 const wrapped=function(...args){return handler.call(this,original,args);};
 wrapped.__cenmObservedRead=!!original.__cenmObservedRead;
 wrapped.__cenmSigningRefreshObserver=true;window[name]=wrapped;
}
wrap('XACNHAN_KY_KQ',function(original,args){
 const w=window.__cenmNativeSigningRefresh;
 if(w && args[0]==='OK' && String(window.b_so_id)===w.id && String(window.b_id_file_ky)===w.file)w.ack=true;
 return original.apply(this,args);
});
wrap('pcchs_hs_P_CHUYEN_HANG',function(original,args){
 const w=window.__cenmNativeSigningRefresh,a=window.__cenmActivity;
 let selected='';try{selected=String(GridX_Fas_layGtriA('ctl00_ContentPlaceHolder1_GR_lke','so_id')).trim();}catch(_){}
 const eligible=w && w.ack && String(window.b_so_id)===w.id && selected===w.id;
 const before=a?.started,result=original.apply(this,args);
 if(eligible && Number.isInteger(before) && a.started>before){w.requested=true;w.started=a.started;}
 return result;
});
wrap('pcchs_hs_P_CHUYEN_HANG_KQ',function(original,args){
 const w=window.__cenmNativeSigningRefresh;let responseId='';
 try{responseId=String(Fas_ChMang(args[0],'#')[0]);}catch(_){}
 const result=original.apply(this,args);
 if(w && w.ack && w.requested && responseId===w.id && String(window.b_so_id)===w.id){w.completed=true;}
 return result;
});
return true;
'@;args=@($RowId,[string]$Attachment.id)}
 }catch{Write-CenmLog 'AUDIT_NATIVE_REFRESH_OBSERVER_UNAVAILABLE' @{RowId=$RowId}}
}

function Test-CenmAuditNativeRefreshReady {
 param([string]$SessionId,[string]$RowId,[string]$FileId)
 if(-not $script:CenmNativeRefreshEnabled){return $false}
 try{
  return [bool](Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script=@'
const w=window.__cenmNativeSigningRefresh;
return !!w && w.initiallyIdle && w.ack && w.requested && w.completed && w.id===arguments[0] && w.file===arguments[1] &&
 String(window.b_so_id)===w.id && Number.isInteger(w.started);
'@;args=@($RowId,$FileId)})
 }catch{return $false}
}
