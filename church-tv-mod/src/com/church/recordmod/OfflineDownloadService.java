package com.church.recordmod;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.util.Locale;

/** Foreground VOD download; incomplete and protected streams are never published. */
public final class OfflineDownloadService extends Service {
    private static final String START="com.church.recordmod.DOWNLOAD_START";
    private static final String CANCEL="com.church.recordmod.DOWNLOAD_CANCEL";
    private static final String CHANNEL="logosbox_offline_download";
    private static final int ID=9240;
    private static volatile boolean active;
    private static volatile String publicStatus="";
    private volatile boolean cancelled;
    private volatile boolean shuttingDown;
    private volatile Thread task;
    private volatile long lastNotice;
    private volatile String notificationTitle="";
    private volatile int latestStartId;
    private static volatile String activeJobId="";
    static boolean isActive(){return active;}
    static String status(){return publicStatus;}
    static synchronized String request(Context context,String url,String title,String date,String thumbnail){
        return request(context,url,title,date,thumbnail,"","");
    }
    static synchronized String request(Context context,String url,String title,String date,String thumbnail,String content,String alternate){
        return request(context,url,title,date,thumbnail,content,alternate,false);
    }
    private static final String NO_AUDIO="이 영상에는 저장할 음성이 없어요.";
    private static final String UNSUPPORTED_AUDIO="이 영상의 음성 형식은 따로 저장할 수 없어요.";
    static synchronized String request(Context context,String url,String title,String date,String thumbnail,String content,String alternate,boolean audioOnly){
        String kind=audioOnly?"음성":"영상";
        if(url==null||!(url.startsWith("https://")||url.startsWith("http://")))return kind+"을 받을 수 없어요";
        if(!AppSettings.downloadWifiAllowed(context))return "Wi-Fi에 연결한 뒤 받아 주세요";
        String id=OfflineIdentity.key(content,title,date,url,audioOnly);
        if(OfflineStore.findSermon(context,content,title,alternate,date,url,audioOnly)!=null)return "이미 보관함에 저장된 "+kind+"이에요";
        OfflineQueue.Job existing=null;
        for(OfflineQueue.Job job:OfflineJobs.list(context))
            if(OfflineIdentity.matches(job.id,job.title,job.date,content,title,alternate,date,url,audioOnly)){existing=job;break;}
        if(existing!=null){
            if(!"failed".equals(existing.state))
                return "downloading".equals(existing.state)?"이미 "+kind+"을 받고 있어요":"이미 "+kind+" 받기가 대기 중이에요";
            // A newly resolved website stream can have fresher access details.
            OfflineJobs.remove(context,existing.id);
        }
        OfflineJobs.add(context,new OfflineQueue.Job(id,url,title==null?"영상":title,
            date==null?"":date,thumbnail==null?"":thumbnail));
        boolean wasActive=active;
        if(!wasActive&&!startQueue(context)){
            OfflineJobs.fail(context,id,"다운로드를 시작하지 못했어요. 다시 시도해 주세요.");
            return "다운로드를 시작하지 못했어요";
        }
        return wasActive?"앞선 받기가 끝나면 시작해요":kind+" 받기를 시작했어요. 파일은 보관함에서 확인할 수 있어요";
    }
    static synchronized String retry(Context context,String id){
        if(!AppSettings.downloadWifiAllowed(context))return "Wi-Fi에 연결한 뒤 다시 시도해 주세요";
        if(!OfflineJobs.retry(context,id))return "다시 시도할 다운로드를 찾지 못했어요";
        boolean wasActive=active;
        if(!wasActive&&!startQueue(context)){
            OfflineJobs.fail(context,id,"다운로드를 시작하지 못했어요. 다시 시도해 주세요.");
            return "다운로드를 시작하지 못했어요";
        }
        return wasActive?"앞선 다운로드가 끝나면 시작해요":"다운로드를 다시 시작했어요";
    }
    static synchronized String resume(Context context){
        if(!AppSettings.downloadWifiAllowed(context))return "Wi-Fi에 연결한 뒤 다시 시작해 주세요";
        if(active)return "다운로드가 진행 중이에요";
        return startQueue(context)?"대기 중인 다운로드를 시작했어요":"다운로드를 시작하지 못했어요";
    }
    private static boolean startQueue(Context context){
        active=true;publicStatus="다운로드 준비 중";
        Intent i=new Intent(context,OfflineDownloadService.class).setAction(START);
        if(!ForegroundServiceStarts.launch(context,i)){active=false;return false;}
        return true;
    }
    static synchronized void cancel(Context context,String id){
        if(id==null||id.isEmpty())return;
        if(id.equals(activeJobId)){
            try{context.startService(new Intent(context,OfflineDownloadService.class).setAction(CANCEL).putExtra("job_id",id));}
            catch(Exception ignored){}
        }else OfflineJobs.remove(context,id);
    }
    @Override public void onCreate(){
        super.onCreate();
        if(Build.VERSION.SDK_INT>=26){
            NotificationManager manager=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
            manager.createNotificationChannel(new NotificationChannel(CHANNEL,"영상·음성 다운로드",
                NotificationManager.IMPORTANCE_LOW));
        }
    }
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        latestStartId=startId;
        if(intent==null){active=false;stopDownloadService(startId);return START_NOT_STICKY;}
        if(CANCEL.equals(intent.getAction())){
            String id=intent.getStringExtra("job_id");
            if(id!=null&&id.equals(activeJobId)){
                cancelled=true;Thread running=task;if(running!=null)running.interrupt();
            }else if(id!=null)OfflineJobs.remove(this,id);
            if(task==null){active=false;stopDownloadService(startId);}
            return START_NOT_STICKY;
        }
        if(!START.equals(intent.getAction()))return START_NOT_STICKY;
        if(task!=null){stopDownloadService(startId);return START_NOT_STICKY;}
        active=true;cancelled=false;shuttingDown=false;
        notificationTitle="말씀 다운로드";
        publicStatus="다운로드 준비 중";
        ForegroundServiceNotifications.promote(this, ID, notification("다운로드 준비 중", true),
            ForegroundServiceNotifications.TYPE_DATA_SYNC);
        task=new Thread(this::runQueue,"LogosboxOfflineDownload");
        task.start();
        return START_NOT_STICKY;
    }
    private void runQueue(){
        while(true){
            OfflineQueue.Job job;
            synchronized(OfflineDownloadService.class){
                job=shuttingDown?null:OfflineJobs.claim(this);
                if(job==null){
                    activeJobId="";
                    if(Build.VERSION.SDK_INT>=24)stopForeground(STOP_FOREGROUND_REMOVE);else stopForeground(true);
                    active=false;task=null;stopDownloadService(latestStartId);return;
                }
                activeJobId=job.id;cancelled=false;Thread.interrupted();
            }
            notificationTitle=job.displayTitle();lastNotice=0;update("다운로드 준비 중");
            download(job);
        }
    }
    private void download(OfflineQueue.Job job){
        File raw=null,converted=null;
        PowerManager.WakeLock wake=null;
        OfflineTransfer.Kind transferKind=null;
        String result="다운로드를 완료하지 못했어요";
        boolean success=false;
        try{
            if(!AppSettings.downloadWifiAllowed(this))throw new IOException("Wi-Fi에 연결한 뒤 다시 시도해 주세요");
            PowerManager power=(PowerManager)getSystemService(POWER_SERVICE);
            if(power!=null){wake=power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"Logosbox:OfflineDownload");wake.acquire(6L*60*60*1000);}
            raw=OfflineStore.temporary(this,".part");
            final File work=raw;
            OfflineTransfer.Result transfer=OfflineTransfer.download(job.url,raw,(finished,total,bytes)->{
                if(!AppSettings.downloadWifiAllowed(this))throw new IOException("Wi-Fi 연결이 끊겼어요. 연결 후 다시 시도해 주세요");
                if(work.getParentFile().getUsableSpace()<96L*1024L*1024L)
                    throw new IOException("저장 공간이 부족해요. 공간을 비운 뒤 다시 시도해 주세요.");
                long now=System.currentTimeMillis();
                if(now-lastNotice>1200){
                    lastNotice=now;
                    String count=total>0?Math.min(100,finished*100/total)+"% (예상) · ":"";
                    update(count+String.format(Locale.KOREA,"%.1f MB",bytes/1048576d)+" 받는 중");
                }
            },()->cancelled,job.audioOnly());
            transferKind=transfer.kind;
            if(job.audioOnly()&&transfer.kind==OfflineTransfer.Kind.HLS_TS)
                android.util.Log.i("LogosboxOffline","AUDIO_ONLY_MUXED_HLS url="+job.url+
                    " (MPEG-TS download before AAC extract; not a separate audio-only playlist)");
            if(cancelled)throw new IOException("다운로드가 취소되었습니다");
            update(job.audioOnly()?"저장할 음성 확인 중":"저장할 영상 확인 중");
            Tracks source=tracks(raw);
            if(!source.audio&&!source.video)throw new IOException("재생할 수 있는 영상이나 음성이 없습니다");
            File finished=raw;
            String ext,mime;
            if(job.audioOnly()&&(source.video||transfer.kind==OfflineTransfer.Kind.HLS_TS)){
                if(!source.audio)throw new IOException(NO_AUDIO);
                update("음성 파일 저장 중");
                if(transfer.kind==OfflineTransfer.Kind.HLS_TS){
                    converted=OfflineStore.temporary(this,".aac");
                    try{
                        MpegTsAacDemux.extractAdts(raw,converted);
                        AdtsDuration.Result demuxed=AdtsDuration.measure(converted);
                        android.util.Log.i("LogosboxOffline","TS_DEMUX frames="+demuxed.frames+
                            " rateHz="+demuxed.sampleRateHz+" ms="+demuxed.durationMs);
                    }catch(IOException demux){
                        throw new IOException("MPEG-TS 음성 추출 실패 · "+
                            (demux.getMessage()==null?"원인을 확인할 수 없습니다":demux.getMessage()),demux);
                    }
                    finished=converted;ext=".aac";mime="audio/aac";
                    StreamFinalizer.verifyPlayable(finished,true,false);
                }else{
                    converted=OfflineStore.temporary(this,".m4a");
                    try{StreamFinalizer.remux(raw,converted,true);}
                    catch(IOException error){
                        if("AAC 음성 트랙이 없습니다".equals(error.getMessage()))
                            throw new IOException(UNSUPPORTED_AUDIO,error);
                        throw error;
                    }
                    finished=converted;ext=".m4a";mime="audio/mp4";
                    StreamFinalizer.verifyPlayable(finished,true,false);
                }
            }else if(transfer.kind==OfflineTransfer.Kind.HLS_TS){
                if(raw.getParentFile().getUsableSpace()<raw.length()+64L*1024L*1024L)
                    throw new IOException("영상을 저장할 공간이 부족해요. 공간을 비운 뒤 다시 시도해 주세요.");
                converted=OfflineStore.temporary(this,source.video?".mp4":".m4a");
                try{
                    StreamFinalizer.remux(raw,converted,!source.video);
                    StreamFinalizer.verifyPlayable(converted,!source.video,source.video&&source.audio);
                    finished=converted;ext=source.video?".mp4":".m4a";
                    mime=source.video?"video/mp4":"audio/mp4";
                }catch(Exception unsupported){
                    if(converted!=null){converted.delete();converted=null;}
                    // Some compatible MPEG-TS files cannot be remuxed on a
                    // particular phone; keep only a source the extractor can read.
                    StreamFinalizer.verifyPlayable(raw,!source.video,source.video&&source.audio);
                    finished=raw;
                    try{ext=extension(raw,source.video);}
                    catch(IOException unknown){ext=".m2ts";}
                    mime=mime(ext,source.video);
                }
            }else if(transfer.kind==OfflineTransfer.Kind.HLS_FMP4){
                ext=source.video?".mp4":".m4a";mime=source.video?"video/mp4":"audio/mp4";
                StreamFinalizer.verifyPlayable(raw,!source.video,source.video&&source.audio);
            }else{
                ext=extension(raw,source.video);
                mime=mime(ext,source.video);
                StreamFinalizer.verifyPlayable(raw,!source.video,source.video&&source.audio);
            }
            Tracks savedTracks=tracks(finished);
            if(job.audioOnly()&&(!savedTracks.audio||savedTracks.video))throw new IOException(NO_AUDIO);
            long expectedDuration=job.audioOnly()&&source.audioDurationMs>0?source.audioDurationMs:transfer.durationMs;
            long savedDurationMs=savedTracks.durationMs;
            if(".aac".equals(ext)){
                try{
                    AdtsDuration.Result adts=AdtsDuration.measure(finished);
                    savedDurationMs=adts.durationMs;
                    android.util.Log.i("LogosboxOffline","ADTS_DURATION frames="+adts.frames+
                        " rateHz="+adts.sampleRateHz+" ms="+adts.durationMs+
                        " extractorMs="+savedTracks.durationMs);
                }catch(IOException adtsError){
                    AppLog.w("LogosboxOffline","ADTS_DURATION_FAILED",adtsError);
                }
            }
            final long toleranceDenom=10L;
            final long slackMs=5000L;
            if(expectedDuration>0&&savedDurationMs>0&&!ext.equals(".m2ts")&&
               savedDurationMs+slackMs<expectedDuration*9/toleranceDenom){
                AppLog.e("LogosboxOffline","LENGTH_MISMATCH expectedMs="+expectedDuration+
                    " savedMs="+savedDurationMs+" extractorMs="+savedTracks.durationMs+
                    " slackMs="+slackMs+" tolerance=0.9 ext="+ext);
                throw new IOException("저장한 파일 길이가 원본과 달라 완료하지 않았습니다");
            }
            savedTracks.durationMs=Math.max(savedTracks.durationMs,savedDurationMs);
            if(cancelled)throw new IOException("다운로드가 취소되었습니다");
            OfflineStore.Item saved=OfflineStore.commit(this,finished,job.title,mime,job.date,ext,savedTracks.durationMs,job.id);
            if(finished==raw)raw=null;else if(finished==converted)converted=null;
            success=true;
            OfflineJobs.complete(this,job.id);
            try{saveThumbnail(job.thumbnail,OfflineStore.thumbnail(this,saved));}catch(Exception ignored){}
            result=job.audioOnly()?"저장 완료 · 보관함에서 들을 수 있어요":"저장 완료 · 보관함에서 볼 수 있어요";
            android.util.Log.i("LogosboxOffline","DOWNLOAD_COMPLETE "+saved.filename);
        }catch(Exception error){
            String reason=error.getMessage();
            if(reason==null||!(reason.startsWith("Wi-Fi")||reason.contains("공간이 부족해요")||
                NO_AUDIO.equals(reason)||UNSUPPORTED_AUDIO.equals(reason)))
                reason="잠시 후 다시 시도해 주세요.";
            result=cancelled&&!shuttingDown?"받기를 취소했어요":shuttingDown?
                "다운로드가 중단됐어요. 다시 시도해 주세요.":"다운로드 실패 · "+reason;
            AppLog.e("LogosboxOffline","DOWNLOAD_FAILED id="+job.id+" audioOnly="+job.audioOnly()+
                " title="+job.title+" kind="+transferKind+" reason="+reason,error);
        }finally{
            if(raw!=null)raw.delete();if(converted!=null)converted.delete();
            if(wake!=null&&wake.isHeld())wake.release();
            if(success||(cancelled&&!shuttingDown))OfflineJobs.complete(this,job.id);
            else OfflineJobs.fail(this,job.id,result);
            publicStatus=result;
            try{NotificationManager manager=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
                manager.notify(ID+1,notification(result,false));}catch(Exception ignored){}
        }
    }
    private void saveThumbnail(String address,File destination){
        if(!AppSettings.downloadWifiAllowed(this)||address==null||!(address.startsWith("https://")||address.startsWith("http://")))return;
        java.net.HttpURLConnection connection=null;
        try{
            connection=(java.net.HttpURLConnection)new java.net.URL(address).openConnection();
            connection.setConnectTimeout(5000);connection.setReadTimeout(5000);
            if(connection.getResponseCode()<200||connection.getResponseCode()>=300)return;
            try(java.io.InputStream in=connection.getInputStream();java.io.FileOutputStream out=new java.io.FileOutputStream(destination)){
                byte[] buf=new byte[8192];int n;long bytes=0;
                while((n=in.read(buf))>0){
                    if(!AppSettings.downloadWifiAllowed(this))throw new IOException("Wi-Fi disconnected");
                    bytes+=n;if(bytes>2L*1024*1024)throw new IOException("thumbnail too large");out.write(buf,0,n);
                }
            }
        }catch(Exception ignored){destination.delete();}
        finally{if(connection!=null)connection.disconnect();}
    }
    private static final class Tracks {boolean video,audio;long durationMs,audioDurationMs;}
    private Tracks tracks(File file)throws IOException{
        MediaExtractor extractor=new MediaExtractor();Tracks result=new Tracks();
        try{
            extractor.setDataSource(file.getAbsolutePath());
            for(int i=0;i<extractor.getTrackCount();i++){
                MediaFormat format=extractor.getTrackFormat(i);
                String type=format.getString(MediaFormat.KEY_MIME);
                if(type==null)continue;
                boolean audio=type.startsWith("audio/"),video=type.startsWith("video/");
                if(!audio&&!video)continue;
                if(format.containsKey(MediaFormat.KEY_DURATION)){
                    long ms=format.getLong(MediaFormat.KEY_DURATION)/1000;
                    result.durationMs=Math.max(result.durationMs,ms);
                    if(audio)result.audioDurationMs=Math.max(result.audioDurationMs,ms);
                }
                extractor.selectTrack(i);extractor.seekTo(0,MediaExtractor.SEEK_TO_CLOSEST_SYNC);
                java.nio.ByteBuffer sample=java.nio.ByteBuffer.allocate(4*1024*1024);
                if(extractor.readSampleData(sample,0)<=0)throw new IOException("영상 데이터가 불완전합니다");
                extractor.unselectTrack(i);
                result.audio|=audio;result.video|=video;
            }
            return result;
        }catch(IOException error){throw error;}
        catch(Exception error){throw new IOException("저장한 영상을 열어 확인하지 못했습니다",error);}
        finally{extractor.release();}
    }
    private static String extension(File file,boolean video)throws IOException{
        byte[] head=new byte[32];int n;
        try(FileInputStream in=new FileInputStream(file)){n=in.read(head);}
        if(n>=8&&head[4]=='f'&&head[5]=='t'&&head[6]=='y'&&head[7]=='p')return video?".mp4":".m4a";
        if(n>=4&&head[0]=='O'&&head[1]=='g'&&head[2]=='g'&&head[3]=='S')return ".ogg";
        if(n>=4&&(head[0]&255)==0x1a&&(head[1]&255)==0x45&&(head[2]&255)==0xdf&&(head[3]&255)==0xa3)return ".webm";
        if(n>=3&&head[0]=='I'&&head[1]=='D'&&head[2]=='3')return ".mp3";
        if(n>=2&&(head[0]&255)==0xff&&(head[1]&0xf6)==0xf0)return ".aac";
        if(n>=2&&(head[0]&255)==0xff&&(head[1]&0xe0)==0xe0)return ".mp3";
        if(n>=1&&(head[0]&255)==0x47)return ".m2ts";
        throw new IOException("이 파일 형식은 오프라인 저장을 지원하지 않습니다");
    }
    private static String mime(String extension,boolean video){
        if(".mp4".equals(extension))return "video/mp4";
        if(".m4a".equals(extension))return "audio/mp4";
        if(".mp3".equals(extension))return "audio/mpeg";
        if(".aac".equals(extension))return "audio/aac";
        if(".ogg".equals(extension))return video?"video/ogg":"audio/ogg";
        if(".webm".equals(extension))return video?"video/webm":"audio/webm";
        return video?"video/mp2t":"audio/mp2t";
    }
    private void stopDownloadService(int startId){
        try{
            if(notificationTitle.isEmpty())notificationTitle="말씀 다운로드";
            String status=publicStatus==null||publicStatus.isEmpty()?"다운로드 준비 중":publicStatus;
            ForegroundServiceNotifications.promote(this, ID, notification(status, false),
                ForegroundServiceNotifications.TYPE_DATA_SYNC);
            if(Build.VERSION.SDK_INT>=24)stopForeground(STOP_FOREGROUND_REMOVE);
            else stopForeground(true);
        }catch(Exception ignored){}
        if(Build.VERSION.SDK_INT>=24)stopSelf(startId);
        else stopSelf();
    }
    private void update(String text){
        publicStatus=text;
        OfflineJobs.notifyChanged();
        try{((NotificationManager)getSystemService(NOTIFICATION_SERVICE)).notify(ID,notification(text,true));}
        catch(Exception ignored){}
    }
    private Notification notification(String status,boolean ongoing){
        Intent open=new Intent(this,RecordingLibraryActivity.class);
        open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP);
        open=FlutterNotificationRoute.open(this,"library",open);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT|(Build.VERSION.SDK_INT>=23?PendingIntent.FLAG_IMMUTABLE:0);
        PendingIntent target=PendingIntent.getActivity(this,ID,open,flags);
        Notification.Builder b=Build.VERSION.SDK_INT>=26?new Notification.Builder(this,CHANNEL):new Notification.Builder(this);
        b.setSmallIcon(ongoing?android.R.drawable.stat_sys_download:
                status.startsWith("저장 완료")?android.R.drawable.stat_sys_download_done:android.R.drawable.stat_notify_error)
            .setContentTitle(notificationTitle).setContentText(status).setStyle(new Notification.BigTextStyle().bigText(status))
            .setContentIntent(target).setOngoing(ongoing).setOnlyAlertOnce(true);
        if(ongoing){
            if(!activeJobId.isEmpty()){
                Intent cancel=new Intent(this,OfflineDownloadService.class).setAction(CANCEL).putExtra("job_id",activeJobId);
                b.addAction(android.R.drawable.ic_delete,"저장 없이 취소",PendingIntent.getService(this,ID+2,cancel,flags));
            }
        }else b.setAutoCancel(true);
        return b.build();
    }
    @Override public void onTimeout(int startId,int fgsType){
        AppLog.w("LogosboxOffline","FGS_TIMEOUT type="+fgsType);
        shuttingDown=true;cancelled=true;Thread running=task;
        if(running!=null)running.interrupt();
        if(Build.VERSION.SDK_INT>=24)stopForeground(STOP_FOREGROUND_REMOVE);
        else stopForeground(true);
        stopDownloadService(startId);
    }
    @Override public void onDestroy(){
        shuttingDown=true;cancelled=true;Thread running=task;
        if(running!=null)running.interrupt();else active=false;
        super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}
