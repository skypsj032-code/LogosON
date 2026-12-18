package com.church.recordmod;

import android.app.Activity;
import android.app.PictureInPictureParams;
import android.content.ClipData;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.media.MediaPlayer;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.AudioFocusRequest;
import android.content.res.AssetFileDescriptor;
import android.os.PowerManager;
import java.util.Locale;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Rational;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.MediaController;
import android.widget.SeekBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import android.widget.VideoView;

/** Plays completed app recordings opened by tapping the result notification. */
public final class RecordedMediaActivity extends Activity implements FullscreenPlayer.OrientationOwner {
    private boolean renderedDark;
    public static final String EXTRA_MEDIA_URI="recorded_media_uri";
    public static final String EXTRA_MIME="recorded_media_mime";
    public static final String EXTRA_FILENAME="recorded_media_name";
    static final String EXTRA_FROM_HOME_LIBRARY="recorded_media_from_home_library";

    private final Handler ui=new Handler(Looper.getMainLooper());
    private VideoView video;
    private MediaPlayer savedVideoPlayer;
    private FullscreenPlayer fullscreen;
    public boolean isFullscreenPlayerActive(){return fullscreen!=null&&fullscreen.isActive();}
    private FrameLayout rootFrame;
    private LinearLayout phoneShell;
    private FrameLayout wideRoot;
    private FrameLayout videoSlot;
    private MediaPlayer audio;
    private AudioManager audioManager;
    private AudioFocusRequest focusRequest;
    private boolean hasAudioFocus=false;
    private SeekBar progress;
    private TextView position;
    private TextView status;
    private Button audioToggle;
    private Button videoToggle;
    private View controls;
    private Uri saved;
    private String mime;
    private String name;
    private boolean audioFile;
    private boolean userPaused=false;
    private boolean pip=false;
    private boolean preparing=false;
    private boolean retryingSavedVideo=false;
    private boolean draggingSavedSeek=false;
    private boolean navigatingInsideApp=false;
    private int mediaGeneration=0;
    private final MiniPlaybackShell miniPlayback=new MiniPlaybackShell(this);
    private SavedPlaybackRecovery.Result recoveredVideo;
    private final Runnable ticker=new Runnable(){
        @Override public void run(){
            if(audio!=null&&progress!=null){
                try{
                    int duration=audio.getDuration();
                    if(duration>0){
                        progress.setMax(duration);
                        progress.setProgress(audio.getCurrentPosition());
                        if(position!=null)position.setText(formatTime(audio.getCurrentPosition())+
                            " / "+formatTime(duration));
                    }
                }catch(Exception ignored){}
                ui.postDelayed(this,650);
            }else if(video!=null&&progress!=null&&!draggingSavedSeek){
                try{
                    int duration=video.getDuration();
                    if(duration>0){
                        progress.setMax(duration);
                        progress.setProgress(Math.min(duration,video.getCurrentPosition()));
                    }
                }catch(Exception ignored){}
                ui.postDelayed(this,650);
            }
        }
    };

    @Override public void onCreate(Bundle state){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(state);
        AppSettings.base(this);
        AppleStyle.window(this);
        loadMedia(getIntent());
    }
    @Override protected void onNewIntent(Intent intent){
        super.onNewIntent(intent);
        if(intent==null)return;
        if(!intent.hasExtra(EXTRA_FROM_HOME_LIBRARY)&&getIntent().getBooleanExtra(EXTRA_FROM_HOME_LIBRARY,false))
            intent.putExtra(EXTRA_FROM_HOME_LIBRARY,true);
        setIntent(intent);
        if(fullscreen!=null){fullscreen.exit();fullscreen.destroy();fullscreen=null;}
        // singleTask playback windows are reused by Android when opening a
        // second recording. Rebind to the NEW URI instead of replaying stale media.
        stopAll();
        cleanRecoveredVideo();
        loadMedia(intent);
    }
    private void loadMedia(Intent i){
        mediaGeneration++;
        retryingSavedVideo=false;
        userPaused=false;
        pip=false;
        preparing=false;
        String raw=i.getStringExtra(EXTRA_MEDIA_URI);
        if((raw==null||raw.isEmpty())&&i.getData()!=null)
            raw=i.getData().toString();
        mime=i.getStringExtra(EXTRA_MIME);
        name=i.getStringExtra(EXTRA_FILENAME);
        if(name==null)name="녹화 파일";
        if(raw==null || raw.isEmpty()){
            Toast.makeText(this,"저장된 파일 경로를 찾을 수 없어요",Toast.LENGTH_LONG).show();
            finish();return;
        }
        saved=Uri.parse(raw);
        // Android MediaStore can return video/mp4 or an empty MIME for some
        // audio/mp4 (M4A) entries. Detect the actual audio collection and file
        // extension instead of silently opening the audio file in VideoView.
        String ext=name.toLowerCase(Locale.US);
        String contentType=null;
        try{contentType=getContentResolver().getType(saved);}catch(Exception ignored){}
        boolean byName=ext.endsWith(".m4a")||ext.endsWith(".aac")||
            ext.endsWith(".mp3")||ext.endsWith(".wav")||ext.endsWith(".ogg")||
            ext.endsWith(".flac");
        boolean byUri=raw.contains("/audio/media/")||raw.contains("/audio/");
        audioFile=byName||byUri||(mime!=null&&mime.startsWith("audio/"))||
            (contentType!=null&&contentType.startsWith("audio/"));
        if(audioFile){
            if(mime==null||!mime.startsWith("audio/"))
                mime=contentType!=null&&contentType.startsWith("audio/")?
                    contentType:"audio/mp4";
        }else if(mime==null||mime.isEmpty())mime=
            contentType==null?"video/mp4":contentType;
        android.util.Log.i("LogosboxRecordPlayer",
            "Recording type detected="+mime+" audio="+audioFile+" scheme="+saved.getScheme());
        // The user selected a different recording from the notification.
        // Pause the previous live video by this explicit action so two
        // programs don't produce overlapping sound.
        PlaybackSessionService session=PlaybackSessionService.get();
        if(session!=null && session.isPlaying())session.userPause();
        build();
        startSavedMedia();
        if(i.getBooleanExtra("share_now",false))
            ui.postDelayed(()->shareMedia(),350);
    }

    private int dp(int n){return (int)(n*getResources().getDisplayMetrics().density+.5f);}
    private TextView text(String value,int size){
        return AppleStyle.label(this,value,size,AppleStyle.INK,false);
    }
    private Button button(String label){
        return AppleStyle.button(this,label,false);
    }
    private void showStatus(String message){
        if(status==null)return;
        status.setText(message);
        status.setVisibility(View.VISIBLE);
    }
    private String formatTime(int ms){
        int sec=Math.max(0,ms/1000);
        return String.format(java.util.Locale.US,"%02d:%02d",sec/60,sec%60);
    }
    private void build(){
        FrameLayout frame=new FrameLayout(this);
        rootFrame=frame;
        frame.setBackgroundColor(AppleStyle.CANVAS);
        phoneShell=new LinearLayout(this);
        phoneShell.setOrientation(LinearLayout.VERTICAL);
        phoneShell.setBackgroundColor(AppleStyle.CANVAS);
        phoneShell.addView(frame,new LinearLayout.LayoutParams(-1,0,1));
        miniPlayback.dock(phoneShell);
        wideRoot=FoldableLayout.attach(this,phoneShell);
        setContentView(wideRoot);
        LinearLayout pageShell=new LinearLayout(this);
        pageShell.setOrientation(LinearLayout.VERTICAL);
        frame.addView(pageShell,new FrameLayout.LayoutParams(-1,-1));
        pageShell.addView(AppleStyle.screenHeader(this,"저장한 파일",null,this::returnToLibrary),
            new LinearLayout.LayoutParams(-1,-2));
        ScrollView contentScroll=new ScrollView(this);
        contentScroll.setFillViewport(true);
        contentScroll.setVerticalScrollBarEnabled(true);
        pageShell.addView(contentScroll,new LinearLayout.LayoutParams(-1,0,1));
        LinearLayout content=new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(16),dp(12),dp(16),dp(24));
        contentScroll.addView(content,new ScrollView.LayoutParams(-1,-2));
        if(Build.VERSION.SDK_INT>=23)
            contentScroll.setOnScrollChangeListener((v,x,y,ox,oy)->positionVideo());
        controls=pageShell;
        TextView title=text(name,20);
        title.setTypeface(AppleStyle.font(this,true));
        title.setMaxLines(2);
        title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        title.setPadding(0,dp(4),0,dp(12));
        content.addView(title,new LinearLayout.LayoutParams(-1,-2));
        LinearLayout playerPanel=new LinearLayout(this);
        playerPanel.setOrientation(LinearLayout.VERTICAL);
        playerPanel.setPadding(dp(12),dp(8),dp(12),dp(12));
        playerPanel.setBackground(AppleStyle.cardBackground(this));
        AppleStyle.styleCardElevation(playerPanel);
        if(audioFile){
            content.addView(playerPanel,new LinearLayout.LayoutParams(-1,-2));
            TextView icon=text("저장한 음성",14);
            icon.setTextColor(AppleStyle.ACCENT);
            icon.setTypeface(AppleStyle.font(this,true));
            icon.setPadding(dp(4),dp(6),0,dp(4));
            LogosIcons.start(icon,LogosIcons.Icon.HEADPHONES);
            playerPanel.addView(icon,new LinearLayout.LayoutParams(-2,-2));
            status=text("음성 파일을 여는 중…",13);
            status.setGravity(Gravity.CENTER);
            status.setTextColor(AppleStyle.SECONDARY);
            status.setPadding(dp(4),0,dp(4),dp(4));
            playerPanel.addView(status,new LinearLayout.LayoutParams(-1,-2));
            progress=new SeekBar(this);
            progress.setContentDescription("음성 재생 위치");
            android.content.res.ColorStateList tint=
                android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT);
            progress.setProgressTintList(tint);
            progress.setThumbTintList(tint);
            playerPanel.addView(progress,new LinearLayout.LayoutParams(-1,dp(44)));
            position=text("00:00",13);position.setGravity(Gravity.CENTER);
            position.setTextColor(AppleStyle.SECONDARY);
            position.setPadding(0,0,0,dp(12));
            playerPanel.addView(position,new LinearLayout.LayoutParams(-1,-2));
            progress.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
                public void onProgressChanged(SeekBar b,int value,boolean user){
                    if(user&&audio!=null)audio.seekTo(value);
                }
                public void onStartTrackingTouch(SeekBar b){}
                public void onStopTrackingTouch(SeekBar b){}
            });
            Button toggle=button("재생");
            audioToggle=toggle;
            LogosIcons.start(toggle,LogosIcons.Icon.PLAY);
            toggle.setOnClickListener(v->{
                if(audio==null || preparing){
                    Toast.makeText(this,"음성 파일을 열고 있어요",Toast.LENGTH_SHORT).show();
                    return;
                }
                try{
                    if(audio.isPlaying()){
                        userPaused=true;audio.pause();
                        status.setText("");
                        status.setVisibility(View.GONE);
                    }else{
                        userPaused=false;
                        if(audio.getDuration()>0 &&
                           audio.getCurrentPosition()>=audio.getDuration()-500)
                            audio.seekTo(0);
                        audio.start();
                        status.setText("");
                        status.setVisibility(View.GONE);
                    }
                    updateAudioButton();
                }catch(Exception e){
                    showStatus("재생 오류 · 다른 앱으로 열기를 시도해 주세요");
                }
            });
            AppleStyle.accent(toggle,true);
            toggle.setMinHeight(dp(40));
            playerPanel.addView(toggle,new LinearLayout.LayoutParams(-1,-2));
        }else{
            videoSlot=new FrameLayout(this);
            videoSlot.setBackgroundColor(Color.BLACK);
            int width=getResources().getDisplayMetrics().widthPixels-dp(32);
            int height=Math.max(dp(144),Math.min(width*9/16,getResources().getDisplayMetrics().heightPixels-dp(112)));
            content.addView(videoSlot,new LinearLayout.LayoutParams(-1,height));
            video=new VideoView(this);
            video.setKeepScreenOn(true);
            frame.addView(video,new FrameLayout.LayoutParams(-1,height));
            videoSlot.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,oright,obottom)->positionVideo());
            videoSlot.post(this::positionVideo);
            Button fullscreenButton=button("전체화면");
            LogosIcons.start(fullscreenButton, LogosIcons.Icon.FULLSCREEN);
            AppleStyle.quietAction(fullscreenButton,true);
            fullscreenButton.setContentDescription("저장한 영상을 전체화면으로 보기");
            fullscreenButton.setOnClickListener(v->{
                if(fullscreen!=null)fullscreen.enter();
            });
            LinearLayout primary=new LinearLayout(this);
            primary.setGravity(Gravity.CENTER_VERTICAL);
            videoToggle=AppleStyle.button(this,"재생",true);
            videoToggle.setMinHeight(dp(40));
            LogosIcons.start(videoToggle,LogosIcons.Icon.PLAY);
            videoToggle.setOnClickListener(v->toggleSavedVideo());
            primary.addView(videoToggle,new LinearLayout.LayoutParams(0,-2,1));
            fullscreenButton.setMinHeight(dp(40));
            LinearLayout.LayoutParams fullButtonParams=new LinearLayout.LayoutParams(0,-2,1);
            fullButtonParams.leftMargin=dp(8);
            primary.addView(fullscreenButton,fullButtonParams);
            playerPanel.addView(primary,new LinearLayout.LayoutParams(-1,-2));
            status=text("저장한 영상 여는 중…",13);
            status.setGravity(Gravity.CENTER);
            status.setTextColor(AppleStyle.SECONDARY);
            status.setPadding(dp(4),dp(6),dp(4),0);
            playerPanel.addView(status,new LinearLayout.LayoutParams(-1,-2));
            progress=new SeekBar(this);
            progress.setContentDescription("저장 영상 재생 위치");
            android.content.res.ColorStateList tint=
                android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT);
            progress.setProgressTintList(tint);
            progress.setThumbTintList(tint);
            progress.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
                public void onProgressChanged(SeekBar b,int value,boolean user){
                    if(user&&video!=null)video.seekTo(value);
                }
                public void onStartTrackingTouch(SeekBar b){draggingSavedSeek=true;}
                public void onStopTrackingTouch(SeekBar b){draggingSavedSeek=false;}
            });
            playerPanel.addView(progress,new LinearLayout.LayoutParams(-1,dp(44)));
            LinearLayout.LayoutParams panelParams=new LinearLayout.LayoutParams(-1,-2);
            panelParams.topMargin=dp(8);
            content.addView(playerPanel,panelParams);
        }
        LinearLayout.LayoutParams dividerP=new LinearLayout.LayoutParams(-1,Math.max(1,dp(1)));
        dividerP.topMargin=dp(8);dividerP.bottomMargin=dp(10);
        playerPanel.addView(AppleStyle.divider(this),dividerP);
        LinearLayout actions=new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        actions.setGravity(Gravity.CENTER_VERTICAL);
        if(!audioFile){
            Button pip=button("작은 화면");
            LogosIcons.start(pip, LogosIcons.Icon.PIP);
            pip.setMinHeight(dp(44));
            pip.setMinimumHeight(dp(44));
            pip.setBackground(AppleStyle.pressable(this,AppleStyle.subCardBackground(this,AppleStyle.BUTTON)));
            pip.setOnClickListener(v->{
                if(Build.VERSION.SDK_INT<26)return;
                try{enterPictureInPictureMode(new PictureInPictureParams.Builder()
                    .setAspectRatio(new Rational(16,9)).build());}
                catch(Exception e){Toast.makeText(this,"작은 화면 설정을 확인해 주세요",
                    Toast.LENGTH_SHORT).show();}
            });
            actions.addView(pip,new LinearLayout.LayoutParams(0,dp(44),1));
        }
        Button menu=button("파일 옵션");
        LogosIcons.start(menu, LogosIcons.Icon.MORE);
        menu.setMinHeight(dp(44));
        menu.setMinimumHeight(dp(44));
        menu.setBackground(AppleStyle.pressable(this,AppleStyle.subCardBackground(this,AppleStyle.BUTTON)));
        menu.setOnClickListener(v->fileOptions());
        LinearLayout.LayoutParams mp=new LinearLayout.LayoutParams(0,dp(44),1);
        if(!audioFile)mp.leftMargin=dp(8);
        actions.addView(menu,mp);
        playerPanel.addView(actions,new LinearLayout.LayoutParams(-1,-2));
        if(!audioFile){
            fullscreen=new FullscreenPlayer(this,frame,pageShell,video,new FullscreenPlayer.Host(){
                public MediaController.MediaPlayerControl player(){return video;}
                public MediaPlayer mediaPlayer(){return savedVideoPlayer;}
                public boolean isLive(){return false;}
                public String title(){return name;}
                public boolean hasRecordingActions(){return false;}
                public void togglePlayback(){toggleSavedVideo();}
                public void openPip(){
                    if(Build.VERSION.SDK_INT<26){
                        Toast.makeText(RecordedMediaActivity.this,"이 기기는 작은 화면을 지원하지 않아요",Toast.LENGTH_SHORT).show();
                        return;
                    }
                    try{enterPictureInPictureMode(new PictureInPictureParams.Builder()
                        .setAspectRatio(new Rational(16,9)).build());}
                    catch(Exception e){Toast.makeText(RecordedMediaActivity.this,"작은 화면 설정을 확인해 주세요",Toast.LENGTH_SHORT).show();}
                }
                public void toggleListening(){}
                public void recordVideo(){}
                public void recordAudio(){}
                public void moreOptions(){fileOptions();}
                public void restoreVideoPosition(){if(videoSlot!=null)videoSlot.post(()->positionVideo());}
            });
        }
    }
    private void fileOptions(){
        final String[] entries=audioFile?
            new String[]{"이름 변경","음성 편집","NotebookLM으로 보내기",
                "파일 공유","다른 앱으로 재생","보관함으로 돌아가기"}:
            new String[]{"이름 변경","NotebookLM으로 보내기","파일 공유","다른 앱으로 재생","보관함으로 돌아가기"};
        AppleStyle.showFileOptions(this,name,entries,(dialog,which)->{
                String action=entries[which];
                if("이름 변경".equals(action)){
                    stopAll();
                    Intent i=new Intent(this,RecordingNameActivity.class);
                    i.putExtra(RecordingNameActivity.EXTRA_DIRECT_URI,saved.toString());
                    i.putExtra(RecordingNameActivity.EXTRA_DIRECT_NAME,name);
                    i.putExtra(RecordingNameActivity.EXTRA_DIRECT_MIME,mime);
                    startInsideApp(i);
                }else if("음성 편집".equals(action)){
                    stopAll();
                    Intent i=new Intent(this,AudioEditorActivity.class);
                    i.putExtra(AudioEditorActivity.EXTRA_URI,saved.toString());
                    i.putExtra(AudioEditorActivity.EXTRA_NAME,name);
                    i.setClipData(ClipData.newUri(getContentResolver(),name,saved));
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    startInsideApp(i);
                }else if("NotebookLM으로 보내기".equals(action))
                    startInsideApp(NotebookShare.mediaIntent(this,saved,mime,name));
                else if("파일 공유".equals(action))ui.post(this::shareMedia);
                else if("다른 앱으로 재생".equals(action))openExternal();
                else if("보관함으로 돌아가기".equals(action))returnToLibrary();
            });
    }
    /** In-app navigation must not trigger an implicit PiP transition. */
    private void startInsideApp(Intent target){
        navigatingInsideApp=true;
        disableAutomaticPip();
        try{LogosMotion.start(this,target);}
        catch(Exception ex){
            navigatingInsideApp=false;
            AppLog.e("LogosboxRecordPlayer","Could not open screen",ex);
            Toast.makeText(this,"화면을 열지 못했어요. 다시 시도해 주세요.",
                Toast.LENGTH_LONG).show();
        }
    }
    private void disableAutomaticPip(){
        if(Build.VERSION.SDK_INT>=31){
            try{
                setPictureInPictureParams(new PictureInPictureParams.Builder()
                    .setAspectRatio(new Rational(16,9))
                    .setAutoEnterEnabled(false).build());
            }catch(Exception ignored){}
        }
    }
    private void returnToLibrary(){
        navigatingInsideApp=true;
        disableAutomaticPip();
        if(!audioFile&&video!=null){
            try{
                if(video.isPlaying()){
                    Uri playable=recoveredVideo==null?saved:recoveredVideo.playbackUri;
                    PlaybackSessionService.startSaved(this,playable.toString(),name,
                        video.getCurrentPosition(),recoveredVideo);
                    // The session owns any temporary recovery file until stop.
                    recoveredVideo=null;
                }
            }catch(Exception error){
                Toast.makeText(this,"작은 화면을 열지 못했어요",Toast.LENGTH_SHORT).show();
            }
        }
        stopAll();
        if(getIntent().getBooleanExtra(EXTRA_FROM_HOME_LIBRARY,false)&&!isTaskRoot()){
            finish();
            LogosMotion.back(this);
            return;
        }
        // The saved-player Activity has a separate PiP task affinity.
        // NEW_TASK here selects the existing Logosbox main task instead of
        // creating a stranded library as a child of the saved player.
        LogosNavigation.go(this,"library");
    }
    private void positionVideo(){
        if(pip||(fullscreen!=null&&fullscreen.isActive())||video==null||videoSlot==null||rootFrame==null)return;
        if(videoSlot.getWidth()<=0)return;
        int[] rootPos=new int[2],targetPos=new int[2];
        rootFrame.getLocationInWindow(rootPos);
        videoSlot.getLocationInWindow(targetPos);
        FrameLayout.LayoutParams params=new FrameLayout.LayoutParams(
            videoSlot.getWidth(),videoSlot.getHeight());
        params.leftMargin=targetPos[0]-rootPos[0];
        params.topMargin=targetPos[1]-rootPos[1];
        video.setLayoutParams(params);
    }

    private void requestAudioFocus(){
        try{
            audioManager=(AudioManager)getSystemService(AUDIO_SERVICE);
            if(audioManager==null)return;
            if(Build.VERSION.SDK_INT>=26){
                focusRequest=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(new AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                    .setWillPauseWhenDucked(false)
                    .setOnAudioFocusChangeListener(change->{
                        AppLog.i("LogosboxRecordPlayer","AUDIO_FOCUS change="+AppLog.focusName(change)
                            +" userPaused="+userPaused+" preparing="+preparing+" live=false");
                        if(audio==null)return;
                        if(change==AudioManager.AUDIOFOCUS_LOSS||
                           change==AudioManager.AUDIOFOCUS_LOSS_TRANSIENT){
                            if(audio.isPlaying())audio.pause();
                        }else if(change==AudioManager.AUDIOFOCUS_GAIN &&
                            !userPaused&&!preparing){
                            try{if(!audio.isPlaying())audio.start();}
                            catch(Exception ignored){}
                        }
                    }).build();
                hasAudioFocus=audioManager.requestAudioFocus(focusRequest)==
                    AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
                AppLog.i("LogosboxRecordPlayer","AUDIO_FOCUS_REQUEST granted="+hasAudioFocus+" live=false");
            }else{
                hasAudioFocus=audioManager.requestAudioFocus(null,
                    AudioManager.STREAM_MUSIC,AudioManager.AUDIOFOCUS_GAIN)==
                    AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
            }
        }catch(Exception ex){
            AppLog.w("LogosboxRecordPlayer","Audio focus request failed",ex);
        }
    }
    private void releaseAudioFocus(){
        try{
            if(audioManager!=null&&hasAudioFocus){
                if(Build.VERSION.SDK_INT>=26&&focusRequest!=null)
                    audioManager.abandonAudioFocusRequest(focusRequest);
                else audioManager.abandonAudioFocus(null);
            }
        }catch(Exception ignored){}
        audioManager=null;
        focusRequest=null;
        hasAudioFocus=false;
    }
    private void setAudioSource(MediaPlayer player)throws Exception{
        try{
            player.setDataSource(this,saved);
        }catch(Exception first){
            // A few provider implementations reject the context-URI overload.
            // Retry using the media file descriptor, without requiring broad
            // external storage permissions.
            try(AssetFileDescriptor file=getContentResolver()
                    .openAssetFileDescriptor(saved,"r")){
                if(file==null)throw first;
                long length=file.getLength();
                if(length==AssetFileDescriptor.UNKNOWN_LENGTH)
                    player.setDataSource(file.getFileDescriptor());
                else player.setDataSource(file.getFileDescriptor(),
                    file.getStartOffset(),length);
            }catch(Exception second){
                second.addSuppressed(first);
                throw second;
            }
        }
    }
    private void markAudioState(String state){
        if(audioToggle!=null)audioToggle.setContentDescription(state);
        View root=findViewById(android.R.id.content);
        if(root!=null)root.setContentDescription(state);
    }
    private void updateAudioButton(){
        if(audioToggle==null)return;
        boolean playing=false;
        try{playing=audio!=null&&!preparing&&audio.isPlaying();}catch(IllegalStateException ignored){}
        audioToggle.setText(playing?"일시정지":"재생");
        LogosIcons.start(audioToggle, playing?LogosIcons.Icon.PAUSE:LogosIcons.Icon.PLAY);
    }
    private void updateVideoButton(){
        if(videoToggle==null || video==null)return;
        boolean playing=video.isPlaying();
        videoToggle.setText(playing?"일시정지":"재생");
        LogosIcons.start(videoToggle,playing?LogosIcons.Icon.PAUSE:LogosIcons.Icon.PLAY);
    }
    private void toggleSavedVideo(){
        if(video==null)return;
        try{
            if(video.isPlaying()){userPaused=true;video.pause();}
            else{userPaused=false;video.start();}
            updateVideoButton();
            if(savedVideoPlayer!=null){
                status.setText("");
                status.setVisibility(View.GONE);
            }
            refreshAutomaticPip();
        }catch(IllegalStateException ignored){}
    }
    private void startSavedMedia(){
        if(audioFile){
            try{
                preparing=true;
                requestAudioFocus();
                audio=new MediaPlayer();
                audio.setAudioAttributes(new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
                audio.setWakeMode(getApplicationContext(),PowerManager.PARTIAL_WAKE_LOCK);
                setAudioSource(audio);
                audio.setOnPreparedListener(p->{
                    preparing=false;
                    try{
                        int length=p.getDuration();
                        if(length>0 && progress!=null)progress.setMax(length);
                        if(!userPaused){
                            p.start();
                            markAudioState("녹음 재생 중");
                            status.setText("");
                        status.setVisibility(View.GONE);
                        }else{
                            markAudioState("녹음 재생 완료");
                            status.setText("");
                            status.setVisibility(View.GONE);
                        }
                        updateAudioButton();
                        ui.post(ticker);
                    }catch(Exception ex){
                        AppLog.e("LogosboxRecordPlayer",
                            "Audio start failed",ex);
                        showStatus("재생할 수 없어요. 파일 옵션에서 다른 앱으로 재생해 보세요.");
                    }
                });
                audio.setOnCompletionListener(p->{
                    userPaused=true;
                    markAudioState("녹음 재생 완료");
                    if(status!=null)showStatus("재생이 끝났어요");
                    updateAudioButton();
                });
                audio.setOnErrorListener((p,what,extra)->{
                    preparing=false;
                    AppLog.e("LogosboxRecordPlayer",
                        "M4A playback failure what="+what+" extra="+extra);
                    showStatus("음성을 재생할 수 없어요. 파일 옵션에서 다른 앱으로 재생해 보세요.");
                    return true;
                });
                audio.prepareAsync();
            }catch(Exception e){
                preparing=false;
                AppLog.e("LogosboxRecordPlayer","M4A open error",e);
                showStatus("파일을 열 수 없어요. 파일 옵션에서 다른 앱으로 재생해 보세요.");
            }
        }else{
            try{
                // Android VideoView can prepare before handlers are attached
                // on older Samsung firmware. Attach listeners first.
                final android.widget.VideoView currentVideo=video;
                video.setOnPreparedListener(p->{
                    if(currentVideo!=video || isFinishing())return;
                    savedVideoPlayer=p;
                    status.setText("");
                    status.setVisibility(View.GONE);
                    ui.post(ticker);
                    if(!userPaused){
                        try{currentVideo.start();updateVideoButton();refreshAutomaticPip();
                            currentVideo.setContentDescription("영상 정상 재생 중. 저장 영상 재생 중");}
                        catch(Exception startError){
                            AppLog.e("LogosboxRecordPlayer",
                                "Saved video start failure",startError);
                            if(!retryingSavedVideo)retrySavedVideo(-20,-20);
                            return;
                        }
                        final int generation=mediaGeneration;
                        final int begin=currentVideo.getCurrentPosition();
                        // Some Samsung decoders report prepared without ever
                        // advancing frames or reporting onError. Verify real
                        // playback, rather than claiming success onPrepared.
                        ui.postDelayed(()->{
                            if(isFinishing()||generation!=mediaGeneration||
                               currentVideo!=video||userPaused||pip)return;
                            try{
                                int position=currentVideo.getCurrentPosition();
                                int duration=currentVideo.getDuration();
                                if(currentVideo.isPlaying() &&
                                   (position>begin+120 || duration>0 && duration<4000)){
                                    status.setText("");
                                    status.setVisibility(View.GONE);
                                }else if(!retryingSavedVideo && (duration<=0||duration>4000)){
                                    AppLog.w("LogosboxRecordPlayer",
                                        "Video start stuck; retrying remux position="+position+
                                        " start="+begin+" duration="+duration);
                                    retrySavedVideo(-30,-30);
                                }else if(retryingSavedVideo){
                                    showStatus("영상을 재생할 수 없어요. 파일 옵션에서 다른 앱으로 재생해 보세요.");
                                }
                            }catch(Exception stall){
                                if(!retryingSavedVideo)retrySavedVideo(-31,-31);
                            }
                        },6500);
                    }
                });
                video.setOnCompletionListener(p->{
                    if(currentVideo!=video || isFinishing())return;
                    updateVideoButton();
                    showStatus("영상 재생이 끝났어요");
                });
                video.setOnErrorListener((p,what,extra)->{
                    if(currentVideo!=video || isFinishing())return true;
                    if(!retryingSavedVideo){
                        retrySavedVideo(what,extra);
                    }else{
                        AppLog.e("LogosboxRecordPlayer","Saved video failed what="+what+" extra="+extra);
                        showStatus("이 휴대폰에서 영상을 재생하지 못했어요. 파일 옵션에서 다른 앱으로 재생해 보세요.");
                    }
                    return true;
                });
                video.setVideoURI(saved);
                video.requestFocus();
                // Some Samsung devices never fire onPrepared/onError for a
                // valid-looking but unsupported MPEG-TS file. Avoid hanging
                // forever at the first frame without ever attempting repair.
                final int generation=mediaGeneration;
                ui.postDelayed(()->{
                    if(isFinishing()||generation!=mediaGeneration||
                       video!=currentVideo||userPaused||pip||retryingSavedVideo)return;
                    try{
                        int end=currentVideo.getDuration();
                        int at=currentVideo.getCurrentPosition();
                        if(currentVideo.isPlaying() || end>0&&at>=end-700)return;
                        AppLog.w("LogosboxRecordPlayer",
                            "Saved playback start timed out; attempting repair");
                        retrySavedVideo(-32,-32);
                    }catch(Exception stall){retrySavedVideo(-33,-33);}
                },12500);
            }catch(Exception e){
                AppLog.e("LogosboxRecordPlayer","Video URI failed",e);
                retrySavedVideo(-1,-1);
            }
        }
    }
    private void retrySavedVideo(int what,int extra){
        if(retryingSavedVideo||saved==null)return;
        retryingSavedVideo=true;
        savedVideoPlayer=null;
        final int generation=mediaGeneration;
        final Uri original=saved;
        final String originalMime=mime,originalName=name;
        AppLog.w("LogosboxRecordPlayer","Retrying saved video what="+what+" extra="+extra);
        if(status!=null)showStatus("영상을 다시 열고 있어요. 원본 파일은 그대로 있어요.");
        Thread repair=new Thread(()->{
            SavedPlaybackRecovery.Result result=null;
            try{
                result=SavedPlaybackRecovery.recover(getApplicationContext(),original,
                    originalMime,originalName,msg->ui.post(()->{
                        if(generation==mediaGeneration&&status!=null&&!isFinishing())
                            showStatus(msg);
                    }));
                final SavedPlaybackRecovery.Result ready=result;
                ui.post(()->{
                    if(isFinishing()||generation!=mediaGeneration || video==null){
                        ready.deleteTemporary();return;
                    }
                    cleanRecoveredVideo();
                    recoveredVideo=ready;
                    showStatus(ready.description);
                    try{
                        video.setVideoURI(ready.playbackUri);
                        video.requestFocus();
                    }catch(Exception error){
                        AppLog.e("LogosboxRecordPlayer","Recovered video failed to open",error);
                        showStatus("영상을 열지 못했어요. 파일 옵션에서 다른 앱으로 재생해 보세요.");
                    }
                });
            }catch(Exception error){
                AppLog.e("LogosboxRecordPlayer","Saved video recovery failed",error);
                if(result!=null)result.deleteTemporary();
                ui.post(()->{
                    if(generation==mediaGeneration&&status!=null&&!isFinishing())
                        showStatus("영상을 다시 열지 못했어요. 원본은 그대로 있어요. 파일 옵션에서 다른 앱으로 재생해 보세요.");
                });
            }
        },"LogosboxSavedVideoRecovery");
        repair.start();
    }
    private void cleanRecoveredVideo(){
        if(recoveredVideo!=null){
            recoveredVideo.deleteTemporary();
            recoveredVideo=null;
        }
    }
    private void shareMedia(){
        try{
            String display=RecordingShare.displayFilename(this,saved,name,mime);
            Uri shareUri=RecordingShare.uriFor(this,saved,display,mime);
            startActivity(Intent.createChooser(
                RecordingShare.sendIntent(this,shareUri,display,mime),"녹화 파일 공유"));
        }catch(Exception e){Toast.makeText(this,"공유할 앱을 찾지 못했어요",Toast.LENGTH_SHORT).show();}
    }
    private void openExternal(){
        try{
            Intent open=new Intent(Intent.ACTION_VIEW);
            open.setDataAndType(saved,mime);
            open.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            open.setClipData(ClipData.newUri(getContentResolver(),name,saved));
            startActivity(Intent.createChooser(open,"영상/음성 앱 선택"));
        }catch(Exception e){Toast.makeText(this,"이 파일을 지원하는 앱이 없어요",Toast.LENGTH_SHORT).show();}
    }
    private void stopAll(){
        userPaused=true;
        ui.removeCallbacks(ticker);
        if(video!=null)try{video.stopPlayback();}catch(Exception ignored){}
        savedVideoPlayer=null;
        if(audio!=null){try{audio.reset();audio.release();}catch(Exception ignored){}audio=null;}
        releaseAudioFocus();
    }
    @Override public void onBackPressed(){
        if(fullscreen!=null&&fullscreen.isActive()){fullscreen.exit();return;}
        // Explicit Back navigates to the library. The PiP button stays separate.
        returnToLibrary();
    }

    @Override public void onResume(){
        super.onResume();
        if(AppleStyle.refreshIfChanged(this,renderedDark))return;
        navigatingInsideApp=false;
        miniPlayback.onResume();
        refreshAutomaticPip();
    }

    @Override protected void onPause(){
        miniPlayback.onPause();
        super.onPause();
    }

    @Override protected void onStop(){
        miniPlayback.onStop();
        super.onStop();
    }
    private void refreshAutomaticPip(){
        if(Build.VERSION.SDK_INT>=31&&!audioFile){
            try{setPictureInPictureParams(new PictureInPictureParams.Builder()
                .setAspectRatio(new Rational(16,9))
                .setAutoEnterEnabled(!navigatingInsideApp&&!userPaused&&video!=null&&
                    video.isPlaying()&&AppSettings.enabled(this,AppSettings.PIP_HOME))
                .build());}catch(Exception ignored){}
        }
    }
    @Override protected void onUserLeaveHint(){
        super.onUserLeaveHint();
        if(navigatingInsideApp)return;
        if(Build.VERSION.SDK_INT>=26&&Build.VERSION.SDK_INT<31&&!audioFile&&video!=null&&
            video.isPlaying()&&AppSettings.enabled(this,AppSettings.PIP_HOME)){
            try{enterPictureInPictureMode(new PictureInPictureParams.Builder()
                .setAspectRatio(new Rational(16,9)).build());}catch(Exception ignored){}
        }
    }
    @Override public void onPictureInPictureModeChanged(boolean isPiP,Configuration conf){
        super.onPictureInPictureModeChanged(isPiP,conf);
        pip=isPiP;
        boolean expanded=fullscreen!=null&&fullscreen.isActive();
        if(controls!=null)controls.setVisibility(isPiP||expanded?View.GONE:View.VISIBLE);
        if(fullscreen!=null)fullscreen.onPictureInPicture(isPiP);
        if(video!=null){
            if(isPiP)video.setLayoutParams(new FrameLayout.LayoutParams(-1,-1));
            else if(!expanded&&videoSlot!=null)videoSlot.post(this::positionVideo);
        }
    }
    @Override public void onConfigurationChanged(Configuration conf){
        super.onConfigurationChanged(conf);
        if(phoneShell!=null)FoldableLayout.relayoutShell(this,phoneShell);
        if(fullscreen!=null&&fullscreen.isActive())fullscreen.onConfigurationChanged();
        else if(videoSlot!=null)videoSlot.post(this::positionVideo);
    }
    @Override protected void onDestroy(){
        if(fullscreen!=null)fullscreen.destroy();
        mediaGeneration++;
        stopAll();
        cleanRecoveredVideo();
        super.onDestroy();
    }
}

