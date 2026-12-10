import {process as nativeProcess} from './moonmarklint.mjs';
self.onmessage=event=>{
  const {id,request}=event.data;
  try {self.postMessage({id,result:JSON.parse(nativeProcess(JSON.stringify(request)))});}
  catch(error) {self.postMessage({id,result:{ok:false,error:{kind:'EngineError',message:String(error)}}});}
};
