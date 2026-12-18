package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.ClipData;
import android.content.ContentUris;
import android.content.Context;
import android.content.ContextWrapper;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.IntentSender;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.MediaStore;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import android.widget.ImageView;
import java.io.File;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** Library for media created by Logosbox; no external-media scraping. */
public final class RecordingLibraryActivity extends Activity {
    private boolean renderedDark;
    private RecordingLibraryScreen screen;
    private MiniPlaybackBar miniPlayer;
    private boolean notebookSelection;

    @Override public void onCreate(Bundle state){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(state);
        AppleStyle.window(this);
        notebookSelection=getIntent()!=null&&getIntent().getBooleanExtra("notebook_select",false);
        LinearLayout whole=new LinearLayout(this);
        whole.setOrientation(LinearLayout.VERTICAL);
        whole.setBackgroundColor(AppleStyle.CANVAS);
        if(notebookSelection)whole.addView(AppleStyle.screenHeader(this,"보낼 파일 선택"),new LinearLayout.LayoutParams(-1,-2));
        ScrollView scroll=new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setVerticalScrollBarEnabled(false);
        LinearLayout list=new LinearLayout(this);
        list.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(list,new ScrollView.LayoutParams(-1,-2));
        whole.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        if(!notebookSelection){
            miniPlayer=new MiniPlaybackBar(this);
            whole.addView(miniPlayer,new LinearLayout.LayoutParams(-1,-2));
            whole.addView(LogosNavigation.create(this,"library"),new LinearLayout.LayoutParams(-1,-2));
        }
        setContentView(whole);
        screen=new RecordingLibraryScreen(this,scroll,list,notebookSelection,
            miniPlayer==null?()->{}:miniPlayer::refresh,state);
        screen.show();
    }
    @Override protected void onSaveInstanceState(Bundle out){
        screen.saveState(out);
        super.onSaveInstanceState(out);
    }
    @Override public void onBackPressed(){
        if(notebookSelection)finish();
        else LogosNavigation.backOrHome(this);
    }
    @Override public void onResume(){
        super.onResume();
        if(AppleStyle.refreshIfChanged(this,renderedDark))return;
        if(miniPlayer!=null)miniPlayer.resetAfterOpen();
        screen.resume();
    }
    @Override protected void onPause(){
        screen.pause();
        super.onPause();
    }
    @Override protected void onStop(){
        if(miniPlayer!=null)miniPlayer.releaseSurface();
        super.onStop();
    }
    @Override protected void onActivityResult(int request,int result,Intent data){
        super.onActivityResult(request,result,data);
        screen.activityResult(request,result);
    }
}

/** Keep the same library view and actions in the tab and standalone entry points. */
final class RecordingLibraryScreen extends ContextWrapper {
    private final Activity activity;
    private final boolean notebookSelection;
    private final Runnable refreshPlayback;
    private static final int DELETE_REQUEST=781;
    private static final android.util.LruCache<String,android.graphics.Bitmap> THUMB_CACHE=new android.util.LruCache<>(24);
    private static final java.util.concurrent.ExecutorService THUMB_WORKERS=java.util.concurrent.Executors.newFixedThreadPool(2);
    private static final class Entry {
        final Uri uri;final String name,mime,sourceDate,thumbnailPath;final long bytes,date,durationMs;final boolean offline;
        Entry(Uri uri,String name,String mime,long bytes,long date,long durationMs){
            this(uri,name,mime,bytes,date,durationMs,false,"");
        }
        Entry(Uri uri,String name,String mime,long bytes,long date,long durationMs,boolean offline,String sourceDate){
            this(uri,name,mime,bytes,date,durationMs,offline,sourceDate,"");
        }
        Entry(Uri uri,String name,String mime,long bytes,long date,long durationMs,boolean offline,String sourceDate,String thumbnailPath){
            this.uri=uri;this.name=name;this.mime=mime;
            this.bytes=bytes;this.date=date;this.durationMs=durationMs;this.offline=offline;
            this.sourceDate=sourceDate==null?"":sourceDate;
            this.thumbnailPath=thumbnailPath==null?"":thumbnailPath;
        }
        boolean isAudio(){return mime.startsWith("audio/");}
    }
    private final List<Entry> files=new ArrayList<Entry>();
    private final SimpleDateFormat dates=new SimpleDateFormat("yyyy.MM.dd HH:mm",Locale.KOREA);
    private final LinearLayout list;
    private final ScrollView listScroll;
    private String filter="all";
    private boolean downloadJobsExpanded;
    private int resumeCount=0;
    private String lastFingerprint="";
    private boolean lastPendingNaming=false;
    private String lastRecoveryFingerprint="";
    private String lastQueueFingerprint="";
    private final android.os.Handler offlineUi=new android.os.Handler(android.os.Looper.getMainLooper());
    private TextView offlineProgress;
    private boolean wasDownloading;
    private BroadcastReceiver recordingReadyReceiver;
    private AlertDialog recoveryWaiting;
    private final Runnable offlinePoll=new Runnable(){
        @Override public void run(){
            refreshPlayback.run();
            boolean active=OfflineDownloadService.isActive();
            if(active&&offlineProgress!=null)offlineProgress.setText(OfflineDownloadService.status());
            boolean finished=wasDownloading&&!active;
            if(finished||!queueFingerprint().equals(lastQueueFingerprint)){
                String status=OfflineDownloadService.status();
                show();
                if(finished&&status!=null&&!status.isEmpty())Toast.makeText(activity,status,Toast.LENGTH_LONG).show();
            }
            wasDownloading=active;
            offlineUi.postDelayed(this,1500);
        }
    };
    private int dp(int n){return AppleStyle.dp(this,n);}
    private LinearLayout col(){
        LinearLayout x=new LinearLayout(this);x.setOrientation(LinearLayout.VERTICAL);return x;
    }
    private LinearLayout row(){
        LinearLayout x=new LinearLayout(this);
        x.setOrientation(LinearLayout.HORIZONTAL);
        x.setGravity(Gravity.CENTER_VERTICAL);
        return x;
    }
    private LinearLayout.LayoutParams block(int top,int bottom){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);p.bottomMargin=dp(bottom);return p;
    }
    private String size(long n){
        if(n>=1073741824L)return String.format(Locale.US,"%.1fGB",n/1073741824d);
        if(n>=1048576L)return String.format(Locale.US,"%.1fMB",n/1048576d);
        return Math.max(0,n)/1024L+"KB";
    }
    RecordingLibraryScreen(Activity activity,ScrollView scroll,LinearLayout list,
                           boolean notebookSelection,Runnable refreshPlayback,Bundle state){
        super(activity);
        this.activity=activity;
        this.listScroll=scroll;
        this.list=list;
        this.notebookSelection=notebookSelection;
        this.refreshPlayback=refreshPlayback;
        list.setPadding(dp(16),dp(14),dp(16),dp(28));
        if(state!=null){
            filter=state.getString("library_filter",filter);
            downloadJobsExpanded=state.getBoolean("library_download_jobs",downloadJobsExpanded);
        }
    }
    void saveState(Bundle out){
        out.putString("library_filter",filter);
        out.putBoolean("library_download_jobs",downloadJobsExpanded);
    }
    void pause(){
        dismissRecoveryWaiting();
        offlineUi.removeCallbacks(offlinePoll);
        if(recordingReadyReceiver!=null){
            unregisterReceiver(recordingReadyReceiver);
            recordingReadyReceiver=null;
        }
    }
    /** Do not rebuild the entire file list every time a saved player returns.
     * Keep the scroll position and the same button elements unless the file
     * collection or pending naming state actually changed.
     */
    void resume(){
        if(recordingReadyReceiver!=null)return;
        recordingReadyReceiver=new BroadcastReceiver(){
            @Override public void onReceive(Context context,Intent intent){show();}
        };
        IntentFilter ready=new IntentFilter(RecordingNames.ACTION_READY);
        if(Build.VERSION.SDK_INT>=33)
            registerReceiver(recordingReadyReceiver,ready,Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(recordingReadyReceiver,ready);
        offlineUi.post(offlinePoll);
        if(++resumeCount==1){
            offlineUi.postDelayed(()->{if(recordingReadyReceiver!=null)show();},450);
            return;
        }
        files.clear();
        query(MediaStore.Video.Media.EXTERNAL_CONTENT_URI,"연세중앙교회 녹화");
        query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,RecordingService.AUDIO_FOLDER);
        query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,"로고스박스 편집");
        queryOffline();
        String signature=fingerprint();
        boolean pending=RecordingNames.hasPending(this);
        String recovery=recoveryFingerprint();
        if(!signature.equals(lastFingerprint)||pending!=lastPendingNaming||
           !recovery.equals(lastRecoveryFingerprint))show();
    }
    private String recoveryFingerprint(){
        StringBuilder result=new StringBuilder();
        for(File f:RecordingRecovery.pending(this))
            result.append(f.getName()).append(':').append(f.length()).append(';');
        return result.toString();
    }
    private String queueFingerprint(){
        StringBuilder result=new StringBuilder();
        for(OfflineQueue.Job j:OfflineJobs.list(this))
            result.append(j.id).append(':').append(j.state).append(':').append(j.message).append(';');
        return result.toString();
    }
    private String fingerprint(){
        java.util.ArrayList<String> items=new java.util.ArrayList<String>();
        for(Entry e:files){
            items.add(e.uri.toString()+"|"+e.name+"|"+e.date+"|"+
                e.bytes+"|"+e.durationMs+"|"+e.mime);
        }
        java.util.Collections.sort(items);
        return items.toString();
    }
    private void query(Uri table,String folder){
        if(Build.VERSION.SDK_INT<29)return;
        String[] columns={MediaStore.MediaColumns._ID,MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.MIME_TYPE,MediaStore.MediaColumns.SIZE,
            MediaStore.MediaColumns.DATE_ADDED,MediaStore.MediaColumns.DURATION};
        // Only our app's *finished* recordings in our exact folder.
        // Folder-only LIKE queries can accidentally include a file from
        // another app, and unfinished IS_PENDING entries are not playable.
        String base=table.equals(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI)?
            android.os.Environment.DIRECTORY_MUSIC:android.os.Environment.DIRECTORY_MOVIES;
        String path=base+"/"+folder+"/";
        try(Cursor c=getContentResolver().query(table,columns,
                RecordingService.OWNED_FINISHED_MEDIA,new String[]{path,getPackageName()},
                MediaStore.MediaColumns.DATE_ADDED+" DESC")){
            if(c==null)return;
            while(c.moveToNext()){
                String name=c.getString(1),mime=c.getString(2);
                // Some Android media providers classify MPEG-4 audio as
                // video/mp4. Audio entries queried from the audio collection
                // must still open in the recorded-audio player.
                boolean audioCollection=table.equals(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI);
                if(audioCollection&&(mime==null||!mime.startsWith("audio/")))
                    mime="audio/mp4";
                if(name==null||name.length()==0)continue;
                files.add(new Entry(ContentUris.withAppendedId(table,c.getLong(0)),name,
                    mime==null?"video/mp4":mime,Math.max(0,c.getLong(3)),
                    c.getLong(4)*1000,Math.max(0,c.getLong(5))));
            }
        }catch(Exception ex){AppLog.w("Logosbox","Recordings query failed",ex);}
    }
    void show(){
        int previousScroll=listScroll.getScrollY();
        files.clear();
        query(MediaStore.Video.Media.EXTERNAL_CONTENT_URI,"연세중앙교회 녹화");
        query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,RecordingService.AUDIO_FOLDER);
        query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,"로고스박스 편집");
        queryOffline();
        Collections.sort(files,new Comparator<Entry>(){
            public int compare(Entry a,Entry b){return Long.compare(b.date,a.date);}
        });
        lastFingerprint=fingerprint();
        lastPendingNaming=RecordingNames.hasPending(this);
        lastRecoveryFingerprint=recoveryFingerprint();
        lastQueueFingerprint=queueFingerprint();
        list.removeAllViews();
        if(previousScroll>0)listScroll.post(()->listScroll.scrollTo(0,previousScroll));

        LinearLayout header=row();
        TextView title=AppleStyle.label(this,notebookSelection?"보낼 파일 선택":"내 보관함",22,AppleStyle.INK,true);
        header.addView(title,new LinearLayout.LayoutParams(0,-2,1));
        android.widget.ImageButton refresh=AppleStyle.circleIcon(this,LogosIcons.Icon.REFRESH,"보관함 새로고침",
            AppleStyle.SURFACE,AppleStyle.INK);
        refresh.setOnClickListener(v->show());
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.addView(refresh,new LinearLayout.LayoutParams(dp(40),dp(40)));
        if(!notebookSelection)list.addView(header,block(0,6));
        LinearLayout filters=row();
        AppleStyle.segmentBar(filters);
        addFilter(filters,"전체","all");
        addFilter(filters,"받은 영상","offline");
        addFilter(filters,"녹화","video");
        addFilter(filters,"녹음","audio");
        list.addView(filters,block(4,10));
        long bytes=0;for(Entry e:files)bytes+=e.bytes;
        TextView summary=AppleStyle.label(this,
            notebookSelection?"NotebookLM에서 사용할 녹음이나 영상 하나를 골라 주세요.":
                "보관함 전체 "+files.size()+"개  ·  "+size(bytes),
            13,AppleStyle.SECONDARY,false);
        if(notebookSelection)AppleStyle.centerText(summary);
        list.addView(summary,block(0,10));
        wasDownloading=OfflineDownloadService.isActive();
        offlineProgress=null;
        boolean showsDownloads=!notebookSelection&&("all".equals(filter)||"offline".equals(filter));
        if(wasDownloading&&showsDownloads){
            offlineProgress=AppleStyle.label(this,OfflineDownloadService.status(),13,AppleStyle.ACCENT,true);
            offlineProgress.setGravity(Gravity.CENTER);
            offlineProgress.setPadding(dp(12),dp(10),dp(12),dp(10));
            offlineProgress.setBackground(AppleStyle.softAccentBackground(this,12));
            list.addView(offlineProgress,block(0,10));
        }
        List<OfflineQueue.Job> downloads=showsDownloads?OfflineJobs.list(this):java.util.Collections.emptyList();
        if(!downloads.isEmpty()){
            int failed=0;
            for(OfflineQueue.Job job:downloads)if("failed".equals(job.state))failed++;
            String jobsTitle=failed==downloads.size()?"다운로드 실패 · "+failed+"건":
                "다운로드 상태 · "+downloads.size()+"건"+(failed>0?" · 실패 "+failed+"건":"");
            Button jobs=libraryAction(jobsTitle);
            LogosIcons.end(jobs,downloadJobsExpanded?LogosIcons.Icon.DOWN:LogosIcons.Icon.CHEVRON);
            if(android.os.Build.VERSION.SDK_INT>=30)
                jobs.setStateDescription(downloadJobsExpanded?"펼쳐짐":"접힘");
            jobs.setOnClickListener(v->{downloadJobsExpanded=!downloadJobsExpanded;show();});
            list.addView(jobs,block(0,8));
            if(downloadJobsExpanded)for(OfflineQueue.Job job:downloads)addDownloadJob(job);
        }

        final List<File> recoverable=notebookSelection?Collections.emptyList():RecordingRecovery.pending(this);
        if(!recoverable.isEmpty()){
            Button recover=libraryAction("저장하지 못한 녹화 "+recoverable.size()+"개 · 복구하기");
            LogosIcons.end(recover,LogosIcons.Icon.CHEVRON);
            recover.setOnClickListener(v->showRecoveryList());
            list.addView(recover,block(0,8));
        }
        if(!notebookSelection&&RecordingNames.hasPending(this)){
            Button rename=libraryAction("저장한 파일 확인");
            LogosIcons.end(rename,LogosIcons.Icon.CHEVRON);
            rename.setOnClickListener(v->{
                try{
                    launchWithoutAutoPip(()->LogosMotion.start(activity,new Intent(this,RecordingNameActivity.class)));
                }catch(Exception error){
                    Toast.makeText(this,"저장한 파일을 열지 못했어요.",Toast.LENGTH_SHORT).show();
                }
            });
            list.addView(rename,block(0,8));
        }
        LinearLayout entries=col();
        entries.setBackground(AppleStyle.cardBackground(this));
        AppleStyle.styleCardElevation(entries);
        entries.setPadding(0,dp(4),0,dp(4));
        entries.setClipToOutline(true);
        int visible=0;
        for(Entry e:files){
            if(("audio".equals(filter)&&(!e.isAudio()||e.offline))||
               ("video".equals(filter)&&(e.isAudio()||e.offline))||
               ("offline".equals(filter)&&!e.offline))continue;
            if(visible>0)AppleStyle.addDivider(entries,16);
            item(entries,e);visible++;
        }
        if(visible>0)list.addView(entries,block(4,8));
        if(visible==0&&downloads.isEmpty()){
            String emptyText="offline".equals(filter)?"영상 재생 화면에서 ‘영상 받기’ 또는 ‘음성 받기’를 눌러 보세요.":
                "audio".equals(filter)?"녹음을 시작하면 여기에서 들을 수 있어요.":
                "video".equals(filter)?"녹화를 시작하면 여기에서 볼 수 있어요.":"녹화·녹음하거나 다운로드한 파일을 여기에서 열 수 있어요.";
            TextView empty=AppleStyle.label(this,
                Build.VERSION.SDK_INT<29&&!"offline".equals(filter)?
                "이전 안드로이드의 녹화 파일은\n내 파일에서 확인해 주세요.\n"+
                "다운로드한 영상과 음성은 보관함에서 열 수 있어요.":
                "저장한 "+("audio".equals(filter)?"음성 파일":"video".equals(filter)?"영상":"파일")+
                "이 없어요.\n"+emptyText,
                14,AppleStyle.SECONDARY,false);
            empty.setText(MobilePlayerActivity.wordWrap(empty.getText().toString()));
            empty.setGravity(Gravity.CENTER);
            empty.setPadding(dp(20),dp(34),dp(20),dp(34));
            empty.setBackground(AppleStyle.cardBackground(this));
            AppleStyle.styleCardElevation(empty);
            list.addView(empty,block(4,12));
        }
        if(visible==0&&downloads.isEmpty()&&showsDownloads){
            Button browse=AppleStyle.button(this,"홈에서 영상 찾기",true);
            browse.setOnClickListener(v->LogosNavigation.go(activity,"home"));
            list.addView(browse,AppleStyle.fullWidth(this,0,10));
        }
        TextView note=AppleStyle.label(this,
            visible==0?"앱을 삭제하면 다운로드한 파일도 지워져요.":
            "이름 변경과 공유는 파일 옵션에서 할 수 있어요.\n앱을 삭제하면 다운로드한 파일도 지워져요.",
            12,AppleStyle.TERTIARY,false);
        if(visible==0)note.setGravity(Gravity.CENTER);
        if(!notebookSelection)list.addView(note,block(10,0));
        if(resumeCount>1)LogosMotion.reveal(list);
    }
    private Button libraryAction(String title){
        Button action=AppleStyle.button(this,title,false);
        action.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
        action.setMinimumHeight(dp(46));
        action.setPadding(dp(16),dp(8),dp(14),dp(8));
        action.setBackground(AppleStyle.pressable(this,AppleStyle.cardBackground(this)));
        AppleStyle.styleCardElevation(action);
        action.setTextColor(AppleStyle.INK);
        return action;
    }
    private void queryOffline(){
        for(OfflineStore.Item item:OfflineStore.list(this)){
            String thumbnail="";try{thumbnail=OfflineStore.thumbnail(this,item).getAbsolutePath();}catch(Exception ignored){}
            files.add(new Entry(item.uri(),item.title,item.mime,item.bytes,item.created,item.durationMs,true,item.date,thumbnail));
        }
    }
    private void addDownloadJob(OfflineQueue.Job job){
        LinearLayout box=col();box.setPadding(dp(14),dp(12),dp(14),dp(12));
        box.setBackground(AppleStyle.cardBackground(this));
        AppleStyle.styleCardElevation(box);
        TextView name=AppleStyle.label(this,job.displayTitle(),14,AppleStyle.INK,true);
        name.setText(MobilePlayerActivity.wordWrap(name.getText().toString()));
        name.setMaxLines(2);box.addView(name);
        String status="failed".equals(job.state)?job.message:
            "downloading".equals(job.state)?"다운로드 중":"다운로드 대기 중";
        TextView detail=AppleStyle.label(this,status,12,AppleStyle.SECONDARY,false);
        detail.setPadding(0,dp(5),0,dp(8));box.addView(detail);
        LinearLayout actions=row();
        if("failed".equals(job.state)||("waiting".equals(job.state)&&!OfflineDownloadService.isActive())){
            Button retry=AppleStyle.button(this,"failed".equals(job.state)?"다시 시도":"다운로드 시작",true);
            retry.setOnClickListener(v->{
                String message="failed".equals(job.state)?OfflineDownloadService.retry(this,job.id):OfflineDownloadService.resume(this);
                Toast.makeText(this,message,Toast.LENGTH_LONG).show();show();
            });
            actions.addView(retry,new LinearLayout.LayoutParams(0,dp(44),1));
        }
        Button cancel=AppleStyle.button(this,"failed".equals(job.state)?"목록에서 삭제":"저장 없이 취소",false);
        cancel.setOnClickListener(v->{OfflineDownloadService.cancel(this,job.id);show();});
        LinearLayout.LayoutParams cancelSize=new LinearLayout.LayoutParams(0,dp(44),1);
        cancelSize.leftMargin=dp(6);actions.addView(cancel,cancelSize);
        box.addView(actions);list.addView(box,block(0,10));
    }
    private void showRecoveryList(){
        final List<File> files=RecordingRecovery.pending(this);
        if(files.isEmpty()){show();return;}
        String[] labels=new String[files.size()];
        for(int i=0;i<files.size();i++){
            File file=files.get(i);
            labels[i]=(file.getName().startsWith("capture_audio_")?"음성 녹음":"영상 녹화")+
                " · "+dates.format(new Date(file.lastModified()))+" · "+size(file.length());
        }
        AppleStyle.dialogBuilder(activity,"저장되지 않은 녹화 원본")
            .setItems(labels,(dialog,index)->showRecoveryOptions(files.get(index),labels[index]))
            .setNegativeButton("닫기",null).show();
    }
    private void showRecoveryOptions(File file,String label){
        AppleStyle.dialogBuilder(activity,"녹화를 다시 저장할까요?")
            .setMessage(label+"\n\n저장에 실패해도 녹화 원본은 남아요.")
            .setNegativeButton("취소",null)
            .setNeutralButton("원본 삭제",(d,w)->AppleStyle.dialogBuilder(activity,"녹화 원본을 삭제할까요?")
                .setMessage("삭제한 원본은 복구할 수 없어요.")
                .setNegativeButton("취소",null)
                .setPositiveButton("삭제",(confirm,which)->{
                    try{
                        if(!RecordingRecovery.discard(this,file))throw new java.io.IOException("삭제하지 못했습니다");
                        show();
                    }catch(Exception error){Toast.makeText(this,"파일을 삭제하지 못했어요. 다시 시도해 주세요.",Toast.LENGTH_LONG).show();}
                }).show())
            .setPositiveButton("다시 저장",(d,w)->restoreCapture(file)).show();
    }
    private void dismissRecoveryWaiting(){
        if(recoveryWaiting==null||activity.isDestroyed())return;
        try{
            if(recoveryWaiting.isShowing())recoveryWaiting.dismiss();
        }catch(IllegalArgumentException ignored){}
    }
    private void restoreCapture(File file){
        if(recoveryWaiting!=null)return;
        recoveryWaiting=AppleStyle.dialogBuilder(activity,"녹화 원본 저장 중")
            .setMessage("파일을 확인하고 있어요. 잠시만 기다려 주세요.")
            .setCancelable(false).show();
        final android.content.Context app=getApplicationContext();
        new Thread(()->{
            RecordingRecovery.Result value=null;
            try{value=RecordingRecovery.restore(app,file);}
            catch(Exception error){AppLog.w("LogosboxRecovery","Could not save the recording again",error);}
            final RecordingRecovery.Result saved=value;
            activity.runOnUiThread(()->{
                dismissRecoveryWaiting();
                recoveryWaiting=null;
                if(activity.isFinishing()||activity.isDestroyed()||!list.isAttachedToWindow()||recordingReadyReceiver==null)return;
                show();
                if(saved==null){
                    AppleStyle.dialogBuilder(activity,"다시 저장하지 못했어요")
                        .setMessage("녹화 원본은 남아 있어요. 저장 공간을 확인한 뒤 다시 시도해 주세요.")
                        .setPositiveButton("확인",null).show();
                }else{
                    AppleStyle.dialogBuilder(activity,"녹화 원본을 저장했어요")
                        .setMessage(saved.name+(saved.rawFallback?
                            "\n원본 형식으로 저장했어요. 재생 여부를 확인해 주세요.":""))
                        .setPositiveButton("확인",null).show();
                }
            });
        },"LogosboxRecoverySave").start();
    }
    private void addFilter(LinearLayout parent,String name,String id){
        Button button=AppleStyle.segment(parent,name,id.equals(filter));
        button.setOnClickListener(v->{filter=id;show();});
    }
    private String duration(long ms){
        if(ms<=0)return "";
        long t=ms/1000;
        return String.format(Locale.US,"%d:%02d",t/60,t%60);
    }
    private void item(LinearLayout entries,Entry entry){
        LinearLayout line=row();
        line.setPadding(dp(12),dp(10),dp(8),dp(10));
        line.setMinimumHeight(dp(74));
        AppleStyle.quietAction(line,false);
        line.setClickable(true);
        line.setFocusable(true);
        boolean generated=!entry.offline&&RecordingNamePolicy.AUTO_FILE.matcher(entry.name).matches();
        String titleText=generated?RecordingNamePolicy.displayTitle(entry.name):entry.name;
        String dateText=entry.offline&&!entry.sourceDate.isEmpty()?entry.sourceDate:
            dates.format(new Date(RecordingLibraryDates.displayInstant(
                this,entry.uri.toString(),entry.name,entry.date)));
        line.setContentDescription(titleText+" "+dateText+(notebookSelection?" 선택":" 재생"));
        String thumbPath=!entry.isAudio()&&!entry.thumbnailPath.isEmpty()?entry.thumbnailPath:"";
        android.graphics.Bitmap cached=thumbPath.isEmpty()?null:THUMB_CACHE.get(thumbPath);
        if(cached!=null){
            ImageView image=new ImageView(this);image.setImageBitmap(cached);image.setScaleType(ImageView.ScaleType.CENTER_CROP);
            image.setBackground(AppleStyle.subCardBackground(this,10));
            image.setClipToOutline(true);
            line.addView(image,new LinearLayout.LayoutParams(dp(68),dp(46)));
        }else if(!thumbPath.isEmpty()){
            final ImageView image=LogosIcons.image(this,LogosIcons.Icon.PLAY,AppleStyle.SECONDARY);
            image.setBackground(AppleStyle.subCardBackground(this,10));
            image.setClipToOutline(true);
            image.setTag(thumbPath);
            line.addView(image,new LinearLayout.LayoutParams(dp(68),dp(46)));
            THUMB_WORKERS.execute(()->{
                android.graphics.Bitmap decoded=null;
                try{
                    android.graphics.BitmapFactory.Options bounds=new android.graphics.BitmapFactory.Options();bounds.inJustDecodeBounds=true;
                    android.graphics.BitmapFactory.decodeFile(thumbPath,bounds);
                    android.graphics.BitmapFactory.Options scaled=new android.graphics.BitmapFactory.Options();
                    scaled.inSampleSize=1;
                    while(bounds.outWidth/scaled.inSampleSize>256||bounds.outHeight/scaled.inSampleSize>256)scaled.inSampleSize*=2;
                    decoded=android.graphics.BitmapFactory.decodeFile(thumbPath,scaled);
                }catch(Exception ignored){}
                if(decoded==null)return;
                THUMB_CACHE.put(thumbPath,decoded);
                final android.graphics.Bitmap ready=decoded;
                activity.runOnUiThread(()->{
                    if(activity.isFinishing()||(Build.VERSION.SDK_INT>=17&&activity.isDestroyed()))return;
                    if(!thumbPath.equals(image.getTag())||!image.isAttachedToWindow())return;
                    image.setImageTintList(null);
                    image.setScaleType(ImageView.ScaleType.CENTER_CROP);
                    image.setImageBitmap(ready);
                });
            });
        }else{
            // Icon tile by kind: received audio = headphones, recording = camera, voice note = mic.
            ImageView symbol=entry.offline||entry.isAudio()?
                LogosIcons.image(this, entry.isAudio()?LogosIcons.Icon.HEADPHONES:LogosIcons.Icon.PLAY, AppleStyle.SECONDARY):
                tileIcon("logos_record_video",AppleStyle.SECONDARY);
            if(!entry.offline&&entry.isAudio())symbol=tileIcon("logos_ic_mic",AppleStyle.SECONDARY);
            symbol.setBackground(AppleStyle.subCardBackground(this,10));
            line.addView(symbol,new LinearLayout.LayoutParams(dp(68),dp(46)));
        }

        LinearLayout info=col();info.setPadding(dp(12),0,dp(4),0);
        TextView title=AppleStyle.label(this,titleText,15,AppleStyle.INK,true);
        title.setMaxLines(1);
        title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        info.addView(title);
        String detail=dateText;
        if(entry.durationMs>0)detail+="  ·  "+duration(entry.durationMs);
        detail+="  ·  "+size(entry.bytes);
        TextView meta=AppleStyle.label(this,detail,12,AppleStyle.SECONDARY,false);
        if(getResources().getConfiguration().fontScale<1.3f){
            LinearLayout metaRow=row();
            metaRow.addView(kindChip(entry));
            meta.setSingleLine(true);
            meta.setEllipsize(android.text.TextUtils.TruncateAt.END);
            LinearLayout.LayoutParams mp=new LinearLayout.LayoutParams(0,-2,1);
            mp.leftMargin=dp(6);
            metaRow.addView(meta,mp);
            LinearLayout.LayoutParams mrs=new LinearLayout.LayoutParams(-1,-2);
            mrs.topMargin=dp(5);
            info.addView(metaRow,mrs);
        }else{
            LinearLayout.LayoutParams chipSize=new LinearLayout.LayoutParams(-2,-2);
            chipSize.topMargin=dp(4);
            info.addView(kindChip(entry),chipSize);
            meta.setPadding(0,dp(2),0,0);
            info.addView(meta);
        }
        line.addView(info,new LinearLayout.LayoutParams(0,-2,1));
        final String fileDetails=detail;
        line.setOnClickListener(v->{
            if(notebookSelection)confirmNotebook(entry,titleText,fileDetails);
            else open(entry);
        });
        if(notebookSelection){
            ImageView arrow=LogosIcons.image(this,LogosIcons.Icon.CHEVRON,AppleStyle.SECONDARY);
            arrow.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            line.addView(arrow,new LinearLayout.LayoutParams(dp(32),dp(36)));
        }else{
            android.widget.ImageButton more=LogosIcons.button(this,LogosIcons.Icon.MORE,titleText+" "+dateText+" 더보기");
            AppleStyle.quietAction(more,false);
            more.setOnClickListener(v->showActions(entry));
            line.addView(more,new LinearLayout.LayoutParams(dp(48),dp(48)));
        }
        entries.addView(line,block(0,0));
    }
    private ImageView tileIcon(String drawable,int tint){
        ImageView image=new ImageView(this);
        image.setScaleType(ImageView.ScaleType.CENTER);
        int id=getResources().getIdentifier(drawable,"drawable",getPackageName());
        if(id!=0)image.setImageDrawable(getDrawable(id));
        image.setImageTintList(android.content.res.ColorStateList.valueOf(tint));
        image.setImportantForAccessibility(ImageView.IMPORTANT_FOR_ACCESSIBILITY_NO);
        return image;
    }
    /** Plan A kind chip: icon + 받은 영상 / 받은 음성 / 녹화 / 녹음. */
    private View kindChip(Entry entry){
        LinearLayout chip=row();
        chip.setPadding(dp(8),dp(2),dp(9),dp(2));
        chip.setBackground(AppleStyle.rounded(this,entry.offline?AppleStyle.SOFT_RED:AppleStyle.CONTROL,999));
        boolean audio=entry.isAudio();
        String label=entry.offline?(audio?"받은 음성":"받은 영상"):(audio?"녹음":"녹화");
        if(!entry.offline&&!audio){
            View dot=new View(this);
            android.graphics.drawable.GradientDrawable d=new android.graphics.drawable.GradientDrawable();
            d.setShape(android.graphics.drawable.GradientDrawable.OVAL);
            d.setColor(AppleStyle.liveDot());
            dot.setBackground(d);
            LinearLayout.LayoutParams ds=new LinearLayout.LayoutParams(dp(7),dp(7));
            ds.rightMargin=dp(5);
            chip.addView(dot,ds);
        }else{
            String icon=entry.offline?"logos_ic_download":"logos_ic_mic";
            ImageView mark=tileIcon(icon,entry.offline?AppleStyle.ACCENT:AppleStyle.INK);
            mark.setScaleType(ImageView.ScaleType.FIT_CENTER);
            LinearLayout.LayoutParams ms=new LinearLayout.LayoutParams(dp(14),dp(14));
            ms.rightMargin=dp(4);
            chip.addView(mark,ms);
        }
        TextView text=AppleStyle.label(this,label,12,entry.offline?AppleStyle.ACCENT:AppleStyle.INK,true);
        chip.addView(text);
        chip.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        return chip;
    }
    private void showActions(Entry entry){
        String[] options=entry.offline?
            new String[]{"재생","이름 변경","NotebookLM으로 보내기","공유","삭제"}:entry.isAudio()?
            new String[]{"재생","이름 변경","음성 편집","NotebookLM으로 보내기","공유","삭제"}:
            new String[]{"재생","이름 변경","NotebookLM으로 보내기","공유","삭제"};
        AppleStyle.showFileOptions(activity,entry.name,options,(dialog,which)->{
                String selected=options[which];
                if("재생".equals(selected))open(entry);
                else if("이름 변경".equals(selected)){
                    String filename=entry.name;
                    if(entry.offline){
                        OfflineStore.Item saved=OfflineStore.find(this,entry.uri);
                        if(saved!=null)filename=saved.displayName();
                    }
                    Intent i=new Intent(this,RecordingNameActivity.class);
                    i.putExtra(RecordingNameActivity.EXTRA_DIRECT_URI,entry.uri.toString());
                    i.putExtra(RecordingNameActivity.EXTRA_DIRECT_NAME,filename);
                    i.putExtra(RecordingNameActivity.EXTRA_DIRECT_MIME,entry.mime);
                    LogosMotion.start(activity,i);
                }else if("음성 편집".equals(selected)){
                    Intent i=new Intent(this,AudioEditorActivity.class);
                    i.putExtra(AudioEditorActivity.EXTRA_URI,entry.uri.toString());
                    i.putExtra(AudioEditorActivity.EXTRA_NAME,entry.name);
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    LogosMotion.start(activity,i);
                }else if("NotebookLM으로 보내기".equals(selected))
                    sendNotebook(entry);
                else if("공유".equals(selected))offlineUi.post(()->share(entry));
                else if("삭제".equals(selected))delete(entry);
            });
    }
    private void confirmNotebook(Entry entry,String title,String details){
        LinearLayout panel=col();
        panel.setPadding(dp(23),dp(8),dp(23),dp(9));
        panel.addView(AppleStyle.label(this,title,18,AppleStyle.INK,true));
        panel.addView(AppleStyle.label(this,details,13,AppleStyle.SECONDARY,false),block(4,8));
        panel.addView(AppleStyle.label(this,"음성을 준비한 뒤 보낼 수 있어요.",14,AppleStyle.INK,false));
        AppleStyle.dialogBuilder(activity,"선택한 파일")
            .setView(panel).setNegativeButton("취소",null)
            .setPositiveButton("음성 준비",(dialog,which)->{
                activity.setResult(Activity.RESULT_OK,NotebookShare.mediaData(activity,entry.uri,entry.mime,entry.name));
                activity.finish();
                LogosMotion.back(activity);
            }).show();
    }

    private void sendNotebook(Entry entry){
        LogosMotion.start(activity,NotebookShare.mediaIntent(activity,entry.uri,entry.mime,entry.name));
    }
    private void open(Entry e){
        Intent i=new Intent(this,RecordedMediaActivity.class);
        i.putExtra(RecordedMediaActivity.EXTRA_MEDIA_URI,e.uri.toString());
        i.putExtra(RecordedMediaActivity.EXTRA_MIME,e.mime);
        i.putExtra(RecordedMediaActivity.EXTRA_FILENAME,e.name);
        if(activity instanceof MobileHomeActivity)
            i.putExtra(RecordedMediaActivity.EXTRA_FROM_HOME_LIBRARY,true);
        i.setData(e.uri);i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        LogosMotion.start(activity,i);
    }
    private interface WindowLaunch {
        void start() throws IntentSender.SendIntentException;
    }
    private void launchWithoutAutoPip(WindowLaunch launch) throws IntentSender.SendIntentException {
        MobileHomeActivity home=activity instanceof MobileHomeActivity?(MobileHomeActivity)activity:null;
        if(home!=null)home.prepareInternalNavigation();
        try{
            launch.start();
        }catch(IntentSender.SendIntentException|RuntimeException error){
            if(home!=null)home.cancelInternalNavigation();
            throw error;
        }
    }
    private void share(Entry e){
        try{
            String display=RecordingShare.displayFilename(this,e.uri,e.name,e.mime);
            Uri shareUri=RecordingShare.uriFor(this,e.uri,display,e.mime);
            Intent chooser=Intent.createChooser(
                RecordingShare.sendIntent(this,shareUri,display,e.mime),"녹화 파일 공유");
            launchWithoutAutoPip(()->activity.startActivity(chooser));
        }catch(Exception ex){
            Toast.makeText(this,"공유할 앱이 없어요",Toast.LENGTH_SHORT).show();
        }
    }
    private void delete(Entry e){
        AppleStyle.dialogBuilder(activity,e.offline?"다운로드 삭제":"녹화 파일 삭제")
            .setMessage(e.name+"\n삭제한 파일은 복구할 수 없어요.")
            .setNegativeButton("취소",null)
            .setPositiveButton("삭제",(d,w)->{
                try{
                    if(e.offline){
                        if(OfflineStore.remove(this,e.uri))show();
                        else Toast.makeText(this,"삭제할 파일을 찾지 못했어요",Toast.LENGTH_SHORT).show();
                    }else if(Build.VERSION.SDK_INT>=30){
                        PendingIntent request=MediaStore.createDeleteRequest(
                            getContentResolver(),Collections.singletonList(e.uri));
                        launchWithoutAutoPip(()->activity.startIntentSenderForResult(
                            request.getIntentSender(),DELETE_REQUEST,null,0,0,0));
                    }else{
                        if(getContentResolver().delete(e.uri,null,null)>0)show();
                        else Toast.makeText(this,"삭제되지 않았어요",Toast.LENGTH_SHORT).show();
                    }
                }catch(Exception ex){
                    Toast.makeText(this,"삭제 권한을 확인해 주세요",Toast.LENGTH_LONG).show();
                }
            }).show();
    }
    void activityResult(int request,int result){
        if(request==DELETE_REQUEST&&result==Activity.RESULT_OK)show();
    }
}
