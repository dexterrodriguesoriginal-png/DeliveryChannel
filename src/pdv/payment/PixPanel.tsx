import React,{useEffect,useRef,useState} from 'react';
import {QRCodeSVG} from 'qrcode.react';
import type {OnlinePayment, OnlineProvider} from '../../repositories/paymentRepository';
import type {PdvSaleSummary} from '../../repositories/pdvSaleRepository';
import {formatBRL} from '../pdvErrors';
import {pixState,pollPix,maskDocument,validDocument} from './pix';
import {pixApi} from './pixRepository';
import {useCheckoutDialog} from './useCheckoutDialog';

export type PixAttempt={sale:PdvSaleSummary;provider?:OnlineProvider;taxId?:string};
type Props={attempt:PixAttempt;store:string;slug:string;token:string;online:boolean;
 paid:(id:string)=>void; leave:(renew:boolean)=>void};

export function PixPanel({attempt,store,slug,token,online,paid,leave}:Props){
 const {sale}=attempt,id=sale.order_id;
 const [payment,set]=useState<OnlinePayment|null>(null);
 const [error,warn]=useState('');
 const [now,time]=useState(Date.now);
 const [copy,label]=useState('Copiar código');
 const [busy,lock]=useState(false);
 const [retry,refresh]=useState(0);
 const [taxId,documentId]=useState(attempt.taxId??'');
 const [needDoc,requireDoc]=useState(false);
 const state=pixState(payment,now);
 const dialog=useCheckoutDialog(e=>e.key==='Escape'||e.key==='F5');
 const finish=useRef(paid);
 finish.current=paid;
 const expired=useRef(false);
 const [voided,markVoid]=useState(false);
 const remaining=Math.max(0,Math.ceil((Date.parse(payment?.expiresAt??'')-now)/1000));
 useEffect(()=>{
  if(!online||busy||voided||state==='paid'||state==='expired'||state==='cancelled')return;
  let live=true,stop=()=>{};
  async function read(initial=false){
    try{
      let p=await pixApi.charge(id);
      if(!live)return;
      if(initial&&(!p||p.status==='creating')){
        const provider=p?.provider??attempt.provider??await pixApi.provider(slug);
        if(!provider)throw Error();
        if(provider==='pagbank'&&!validDocument(taxId)){requireDoc(true);return;}
        if(!live)return;
        p=await pixApi.charge(id,provider,provider==='pagbank'?taxId:undefined);
      }
      if(!p)throw Error();
      if(live){set(p);warn('');}
    }catch{
      if(live)warn('Não foi possível consultar ou gerar o PIX. Confira a conexão e a conta da loja.');
      throw Error();
    }
  }
  void read(true).catch(()=>{}).then(()=>{
    if(live)stop=pollPix(()=>read());
  });
  return ()=>{live=false;stop();};
 },[id,online,busy,retry,voided,state==='paid',state==='expired',state==='cancelled']);
 useEffect(()=>{
  const timer=setInterval(()=>time(Date.now()),1000);
  return ()=>clearInterval(timer);
 },[]);
 useEffect(()=>{
  if(state!=='paid'||!payment)return;
  const timer=setTimeout(()=>finish.current(payment.id),1100);
  return ()=>clearTimeout(timer);
 },[state,payment?.id]);
 async function cancel(expire=false){
  lock(true);
  try{
   await pixApi.cancel(token,id,expire?'Expirado':'Cancelado pelo operador');
   markVoid(true);warn('');
   if(!expire)leave(false);
  }catch{
   try{
    const p=await pixApi.charge(id);
    if(p?.status==='paid'){set(p);return;}
   }catch{/* O operador pode repetir sem liberar a venda. */}
   warn('Não foi possível cancelar. Confira o recebimento antes de tentar de novo.');
  }finally{lock(false);}
 }
 useEffect(()=>{
  if(online&&state==='expired'&&!expired.current){expired.current=true;void cancel(true);}
 },[state,online]);
 async function confirm(){
  if(!window.confirm('Conferiu o valor no app do banco?'))return;
  lock(true);
  try{await pixApi.confirm(id);set(await pixApi.charge(id));}
  catch{warn('Não foi possível confirmar. Confira a permissão de recebimento.');}
  finally{lock(false);}
 }
 const settled=state==='paid';
 const ended=voided||state==='cancelled';
 return <dialog ref={dialog} className="pdv-pay pix-panel" aria-label="Pagamento via PIX" onCancel={e=>e.preventDefault()}>
  <div className="pix-body">
   <span>{store} · Pedido nº {sale.order_number}</span>
   <h2>Pagamento via PIX</h2>
   <strong>{formatBRL(sale.total_amount)}</strong>
   <div aria-live="polite" className={'pix-state '+state}>{settled?'✓ PIX recebido':!online?'Sem conexão. Reconecte para continuar.':
    state==='expired'?'PIX expirado':ended?'PIX cancelado':state==='failed'?'Falha no provedor':needDoc?'Identifique o pagador':
    state==='waiting'?'Aguardando pagamento…':error?'PIX indisponível':'Gerando PIX…'}</div>
   {online&&state==='waiting'&&payment?.brcode&&<>
    <QRCodeSVG value={payment.brcode} size={320} marginSize={4} level="M" title="QR Code PIX"/>
    {payment.expiresAt&&<time>Expira em {Math.floor(remaining/60)}:{String(remaining%60).padStart(2,'0')}</time>}
    <input readOnly aria-label="PIX copia e cola" value={payment.brcode} onFocus={e=>e.target.select()}/>
    <button data-start="" onClick={async()=>{try{await navigator.clipboard.writeText(payment.brcode!);label('Código copiado');}catch{label('Selecione e copie o código acima');}}}>{copy}</button>
    {payment.manualConfirmation&&<><b>Confira o valor no app do banco</b>
    {payment.canConfirm?<button className="pay-main" disabled={busy} onClick={confirm}>Confirmar recebimento</button>:<p>Peça a um operador autorizado para confirmar.</p>}</>}
   </>}
   {needDoc&&<label>CPF/CNPJ do cliente<input autoComplete="off" inputMode="numeric" value={maskDocument(taxId)} onChange={e=>documentId(e.target.value.replace(/\D/g,'').slice(0,14))}/></label>}
   {error&&!settled&&<p role="alert">{error}</p>}
   {!settled&&<div className="pix-actions">
    {ended?<button className="pay-main" disabled={!online} onClick={()=>leave(true)}>Gerar novo PIX</button>:
    (error||needDoc||state==='failed'||state==='generating')&&<button disabled={!online||busy||(needDoc&&!validDocument(taxId))} onClick={()=>{requireDoc(false);refresh(n=>n+1);}}>Tentar de novo</button>}
    <button disabled={busy||!online} onClick={()=>ended?leave(false):void cancel()}>{ended||error||state==='failed'?'Trocar forma de pagamento':'Cancelar PIX'}</button>
   </div>}
  </div>
 </dialog>;
}
