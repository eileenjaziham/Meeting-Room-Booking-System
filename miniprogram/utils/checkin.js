// 会议签到：现场拍照 + 定位，两者都拿到才提交。
// 照片只从相机取（不给相册入口），定位用 gcj02，与服务端会议室基准点同坐标系。
const api=require('./api');

/** 后端限制 2,000,000 字符，这里留出余量，超了先降尺寸重压。 */
const MAX_PHOTO_CHARS=1500000;

function invoke(fn,options){return new Promise((resolve,reject)=>fn({...options,success:resolve,fail:reject}));}

function mimeOf(base64){
  if(base64.startsWith('/9j/'))return 'jpeg';
  if(base64.startsWith('iVBORw0KGgo'))return 'png';
  if(base64.startsWith('UklGR'))return 'webp';
  return null;
}

async function readBase64(filePath){
  const fs=wx.getFileSystemManager();
  const file=await invoke(options=>fs.readFile(options),{filePath,encoding:'base64'});
  return file.data;
}

/** 现场拍照并转成 data URL，超限时按宽度再压一次。 */
async function takePhoto(){
  const media=await invoke(options=>wx.chooseMedia(options),{
    count:1,
    mediaType:['image'],
    sourceType:['camera'],
    camera:'back',
    sizeType:['compressed']
  });
  const file=media.tempFiles&&media.tempFiles[0];
  const path=file&&file.tempFilePath;
  if(!path)throw new Error('未获取到照片，请重新拍摄');

  let base64=await readBase64((await invoke(options=>wx.compressImage(options),{src:path,quality:55})).tempFilePath);
  if(base64.length>MAX_PHOTO_CHARS){
    const smaller=await invoke(options=>wx.compressImage(options),{src:path,quality:50,compressedWidth:800});
    base64=await readBase64(smaller.tempFilePath);
  }

  const mime=mimeOf(base64);
  if(!mime)throw new Error('照片格式无法识别，请重新拍摄');
  if(base64.length>MAX_PHOTO_CHARS)throw new Error('照片体积过大，请靠近拍摄或调整角度后重试');
  return 'data:image/'+mime+';base64,'+base64;
}

/** 取一次当前位置（gcj02）。 */
async function locate(){
  try{
    const pos=await invoke(options=>wx.getLocation(options),{
      type:'gcj02',
      isHighAccuracy:true,
      highAccuracyExpireTime:5000
    });
    if(typeof pos.latitude!=='number'||typeof pos.longitude!=='number')throw new Error('bad location');
    return {latitude:pos.latitude,longitude:pos.longitude};
  }catch(e){
    const message=String((e&&e.errMsg)||'');
    if(message.indexOf('auth')>=0||message.indexOf('authorize')>=0){
      throw new Error('未获得位置权限。请在右上角「···」→ 设置 中允许使用位置信息后重试');
    }
    if(message.indexOf('timeout')>=0){
      throw new Error('定位超时，请到窗边或室外开阔处重试');
    }
    throw new Error('定位失败，请确认已开启手机定位后重试');
  }
}

/**
 * 完整签到流程。
 * @param {string} id 预约 ID
 * @param {(stage:'photo'|'location'|'submit')=>void} onStage 阶段回调，用于页面提示当前进度
 */
async function submit(id,onStage){
  if(onStage)onStage('photo');
  const photo=await takePhoto();
  if(onStage)onStage('location');
  const position=await locate();
  if(onStage)onStage('submit');
  return api.call('reservation.checkin',{
    id,
    photo,
    latitude:position.latitude,
    longitude:position.longitude
  });
}

module.exports={submit,takePhoto,locate};
