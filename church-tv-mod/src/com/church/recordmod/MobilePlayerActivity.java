package com.church.recordmod;

import android.app.Activity;
import android.app.PictureInPictureParams;
import android.app.PendingIntent;
import android.app.RemoteAction;
import android.graphics.Rect;
import android.graphics.drawable.Icon;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.media.MediaPlayer;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.text.TextUtils;
import android.util.Rational;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.MediaController;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;

import java.lang.reflect.Method;
import java.lang.ref.WeakReference;
import java.util.Arrays;

import org.json.JSONArray;
import org.json.JSONObject;

/** Touch-friendly video screen for phone, with original TV player as fallback. */
public final class MobilePlayerActivity extends Activity implements FullscreenPlayer.OrientationOwner {
    private boolean renderedDark;

    private final Handler handler=new Handler(Looper.getMainLooper());
    private LinearLayout root;
    private ScrollView scroller;
    private FrameLayout videoFrame;
    private MiniVideoHandoff miniHandoff;
    private FrameLayout displayRoot;
    private FrameLayout phoneColumn;
    private FrameLayout videoChrome;
    private ImageButton chromePlay,chromeRewind,chromeForward;
    private TextView chromePosition,chromeDuration;
    private LinearLayout chromeTimeline;
    private SeekBar chromeSeek;
    private boolean draggingChromeSeek;
    private final Runnable hideVideoChrome=()->showVideoChrome(false);
    private FullscreenPlayer fullscreen;
    public boolean isFullscreenPlayerActive(){return fullscreen!=null&&fullscreen.isActive();}
    private View topBar;
    private LinearLayout playbackActions;
    private LinearLayout recorderActions;
    private LinearLayout downloadActions;
    private Button originalFallback;
    private TextView playerHeading,listenPosition,listenDuration;
    private LinearLayout listenTimeline;
    private SeekBar listenSeek;
    private boolean draggingListenSeek;
    private static volatile WeakReference<MobilePlayerActivity> currentPlayer=
        new WeakReference<MobilePlayerActivity>(null);
    private boolean pipTransition=false;
    private int originalVideoHeight=0;
    private PersistentVideoSurface video;
    private boolean userStopped=false;
    private boolean userPaused=false;
    private TextView status;
    private TextView playbackTitle;
    private TextView recordingStatus;
    private Button playbackToggle,displayModeButton,pagePipButton;
    private Button audioOnlyButton;
    private Button recordAudio;
    private Button recordAction,recordDiscard;
    private Button audioLength;
    private String uri="";
    private String title="연세중앙교회 영상";
    private String sourceDate="";
    private String downloadId="",downloadTitle="",downloadAlt="",downloadThumbnail="";
    private String sermonResumeKey="";
    private boolean live;
    private boolean prepared=false;
    private boolean audioOnly=false;
    private boolean appPaused=false;
    private boolean openingSettings=false;
    private boolean inPip=false;
    private boolean pipExitPending=false;
    private boolean keepAudioFromPip=false;
    private int pausedPosition=0;
    private final ReplayAutoplay autoplay=new ReplayAutoplay();
    private final Runnable autoplayTick=this::tickAutoplay;
    private Intent pendingReplay,previousReplay;
    private Object completedMedia;
    private Button cancelReplay,previousReplayButton;
    private boolean nextReplayStarted;
    private final Runnable recorderUi=new Runnable(){
        @Override public void run(){
            refreshRecordButtons();
            refreshPlaybackButton();
            refreshPreviousReplay();
            handler.postDelayed(this,1000);
        }
    };

    private void refreshRecordButtons(){
        if(recordAction==null||recordAudio==null||recordDiscard==null)return;
        boolean active=RecordingService.activeNow;
        String progress=RecordingService.publicStatus();
        boolean saving=active&&RecordingService.finishingNow;
        recordAction.setText(!active?"영상 녹화":saving?RecordingService.finishingLabel():"중지·저장");
        recordAction.setEnabled(!saving);
        LogosIcons.Icon icon=active?LogosIcons.Icon.STOP:LogosIcons.Icon.RECORD;
        if(recordAction.getTag()!=icon){
            if(active)AppleStyle.accent(recordAction,true);
            else{
                recordAction.setTextColor(AppleStyle.INK);
                AppleStyle.quietAction(recordAction,false);
            }
            recordAction.setTag(icon);
        }
        LogosIcons.start(recordAction,icon);
        recordAudio.setVisibility(active?View.GONE:View.VISIBLE);
        recordDiscard.setVisibility(active&&!saving?View.VISIBLE:View.GONE);
        audioLength.setVisibility(!active&&AppSettings.enabled(this,AppSettings.AUDIO_RECORD)?View.VISIBLE:View.GONE);
        if(recordingStatus!=null){
            recordingStatus.setVisibility(active?View.VISIBLE:View.GONE);
            recordingStatus.setText(saving&&!RecordingService.discardingNow()?
                "저장이 끝나면 보관함에서 확인할 수 있어요":progress);
        }
    }
    private void refreshPlaybackButton(){
        if(playbackToggle==null)return;
        playbackToggle.setEnabled(prepared);
        boolean playing=prepared&&video!=null&&video.isPlaying();
        playbackToggle.setText(playing?"일시정지":"재생");
        LogosIcons.start(playbackToggle, playing?LogosIcons.Icon.PAUSE:LogosIcons.Icon.PLAY);
        if(audioOnly&&!live&&listenSeek!=null){
            int duration=prepared?Math.max(0,video.getDuration()):0;
            listenSeek.setEnabled(duration>0);
            listenDuration.setText(duration>0?FullscreenPlayer.format(duration):"–");
            if(!draggingListenSeek){
                int position=duration>0?Math.min(duration,Math.max(0,video.getCurrentPosition())):0;
                listenSeek.setMax(Math.max(1,duration));
                listenSeek.setProgress(position);
                listenPosition.setText(FullscreenPlayer.format(position));
            }
        }
        refreshVideoChrome();
    }
    private void togglePlayback(){
        if(!prepared||video==null){toast("재생을 연결하고 있어요");return;}
        cancelAutoplay();
        userPaused=video.isPlaying();
        if(userPaused)video.pause();else video.start();
        clearProblem();
        refreshPlaybackButton();
        refreshPipParams();
    }

    @Override public void onCreate(Bundle state){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(state);
        AppleStyle.window(this);
        AppSettings.base(this);
        currentPlayer=new WeakReference<MobilePlayerActivity>(this);
        if(state!=null){
            pausedPosition=Math.max(0,state.getInt("last_video_position",0));
            audioOnly=state.getBoolean("listening_mode",false);
        }else{
            PlaybackSessionService playback=PlaybackSessionService.get();
            if(playback!=null && playback.isListeningMode())audioOnly=true;
        }
        identifyVideo();
        build();
        if(!audioOnly)miniHandoff=MiniVideoHandoff.enter(getIntent(),displayRoot,videoFrame,video,handler);
        requestNotificationPermission();
        startVideo();
    }

    private void identifyVideo(){
        Intent i=getIntent();
        uri="";
        title="연세중앙교회 영상";
        live=false;
        sermonResumeKey="";
        String passedDate=i.getStringExtra("session_date");
        sourceDate=passedDate==null?"":passedDate;
        downloadId=i.getStringExtra("offline_id");
        downloadTitle=i.getStringExtra("offline_title");
        downloadAlt=i.getStringExtra("offline_alt");
        downloadThumbnail=i.getStringExtra("offline_thumbnail");
        String saved=i.getStringExtra("savedVideoUrl");
        if(PlaybackSource.isSaved(saved)){
            uri=saved;live=false;
            String named=i.getStringExtra("session_title");
            title=named==null||named.isEmpty()?"저장한 영상":named;
            return;
        }
        String url=i.getStringExtra("liveUrl");
        if(url!=null&&!url.isEmpty()){
            uri=url;live=true;title=isCtsLive()?MobileHomeActivity.CTS_LIVE_TITLE:"라이브 생방송";return;
        }
        url=i.getStringExtra("bannerUrl");
        if(url!=null&&!url.isEmpty()){
            uri=url;live=false;
            String named=i.getStringExtra("session_title");
            title=named==null||named.isEmpty()?"추천 영상":named;
            sermonResumeKey=resumeKeyFor(i);
            return;
        }
        try {
            Object item=i.getSerializableExtra("Video");
            if(item!=null){
                Method get=item.getClass().getMethod("getUrl");
                Object result=get.invoke(item);
                if(result!=null)uri=String.valueOf(result);
                Method getTitle=item.getClass().getMethod("getTitle");
                Object text=getTitle.invoke(item);
                if(text!=null)title=String.valueOf(text);
                try{
                    Object date=item.getClass().getMethod("getDate").invoke(item);
                    if(sourceDate.isEmpty()&&date!=null)sourceDate=String.valueOf(date);
                }catch(Exception ignored){}
            }
        }catch(Exception ignored){}
        if(live)sermonResumeKey="";
        else sermonResumeKey=resumeKeyFor(i);
    }
    private boolean isCtsLive(){return live&&MobileHomeActivity.CTS_LIVE_URL.equals(uri);}
    private String resumeKeyFor(Intent i){
        String key=SermonPlaybackResume.key(downloadId,downloadAlt,uri,sourceDate);
        if(key.isEmpty()){
            String extraKey=i.getStringExtra(PlaybackSessionService.EXTRA_RESUME_KEY);
            if(extraKey!=null)key=extraKey;
        }
        return key;
    }
    private int dp(float v){return (int)(v*getResources().getDisplayMetrics().density+0.5f);}
    private TextView text(String value,int size,int color,boolean strong){
        TextView t=new TextView(this);
        t.setText(value);t.setTextColor(color);t.setTextSize(size);
        if(strong)t.setTypeface(Typeface.DEFAULT,Typeface.BOLD);
        return t;
    }
    private Button button(String label){
        return AppleStyle.button(this,label,false);
    }
    private Button textAction(String label){
        Button result=button(label);
        AppleStyle.secondaryButton(result);
        return result;
    }
    private LinearLayout row(){
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(LinearLayout.HORIZONTAL);
        l.setGravity(Gravity.CENTER_VERTICAL);
        return l;
    }
    private LinearLayout column(){
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }
    private void addSpacedButton(LinearLayout row,Button b){
        b.setMinHeight(dp(48));
        b.setPadding(dp(6),dp(7),dp(6),dp(7));
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,-1,1);
        p.leftMargin=dp(4);p.rightMargin=dp(4);
        row.addView(b,p);
    }
    private void addRow(LinearLayout container,LinearLayout child,int top){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);
        container.addView(child,p);
    }
    private void build(){
        FrameLayout frame=new FrameLayout(this);
        displayRoot=frame;
        frame.setBackgroundColor(AppleStyle.CANVAS);
        setContentView(frame);
        phoneColumn=new FrameLayout(this);
        frame.addView(phoneColumn,FoldableLayout.shellLayoutParams(this));
        ScrollView sc=new ScrollView(this);
        scroller=sc;
        sc.setFillViewport(true);
        root=column();
        root.setPadding(dp(16),dp(12),dp(16),dp(24));
        root.setClipToPadding(false);
        sc.addView(root,new ScrollView.LayoutParams(-1,-2));
        phoneColumn.addView(sc,new FrameLayout.LayoutParams(-1,-1));

        android.widget.ImageButton menu=LogosIcons.button(this, LogosIcons.Icon.MORE, "영상 재생 더보기");
        menu.setOnClickListener(v->showPlayerMenu());
        View bar=AppleStyle.screenHeader(this,live?"라이브 방송":"영상 재생",menu,()->returnToCatalog("‹ button"));
        topBar=bar;
        FrameLayout headerFrame=(FrameLayout)bar;
        for(int i=0;i<headerFrame.getChildCount();i++){
            View child=headerFrame.getChildAt(i);
            if(child instanceof TextView){playerHeading=(TextView)child;break;}
        }
        root.addView(bar,new LinearLayout.LayoutParams(-1,-2));

        FrameLayout area=new FrameLayout(this);
        videoFrame=area;
        area.setBackgroundColor(Color.BLACK);
        video=new PersistentVideoSurface(this);
        video.setSessionDetails(title,live);
        video.setKeepScreenOn(true);
        // Render media in a stable top-level layer. The scrollable phone UI is
        // hidden in PiP, while video retains its SurfaceView and fills PiP.
        phoneColumn.addView(video,new FrameLayout.LayoutParams(-1,dp(220)));
        buildVideoChrome();
        area.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,oright,obottom)->positionVideo());
        if(Build.VERSION.SDK_INT>=23)sc.setOnScrollChangeListener((v,x,y,oldX,oldY)->positionVideo());
        root.addView(area,videoLayout());
        playbackTitle=text(title,20,AppleStyle.INK,true);
        playbackTitle.setPadding(0,dp(14),0,0);
        playbackTitle.setEllipsize(android.text.TextUtils.TruncateAt.END);
        playbackTitle.setMaxLines(2);
        if(Build.VERSION.SDK_INT>=28)playbackTitle.setAccessibilityHeading(true);
        root.addView(playbackTitle,new LinearLayout.LayoutParams(-1,-2));
        status=text("",13,AppleStyle.SECONDARY,false);
        status.setPadding(0,dp(1),0,dp(2));
        status.setVisibility(View.GONE);
        root.addView(status,new LinearLayout.LayoutParams(-1,-2));
        listenTimeline=row();
        listenPosition=text("00:00",13,AppleStyle.SECONDARY,false);
        listenDuration=text("–",13,AppleStyle.SECONDARY,false);
        listenPosition.setTypeface(Typeface.MONOSPACE);
        listenDuration.setTypeface(Typeface.MONOSPACE);
        listenSeek=new SeekBar(this);
        listenSeek.setContentDescription("듣기 모드 재생 위치");
        listenSeek.setProgressTintList(android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT));
        listenSeek.setThumbTintList(android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT));
        listenTimeline.addView(listenPosition);
        listenTimeline.addView(listenSeek,new LinearLayout.LayoutParams(0,dp(48),1));
        listenTimeline.addView(listenDuration);
        listenTimeline.setVisibility(View.GONE);
        root.addView(listenTimeline);
        listenSeek.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar bar){draggingListenSeek=true;}
            public void onProgressChanged(SeekBar bar,int position,boolean user){
                if(!user)return;
                listenPosition.setText(FullscreenPlayer.format(position));
                if(!draggingListenSeek&&prepared)video.seekTo(position);
            }
            public void onStopTrackingTouch(SeekBar bar){
                draggingListenSeek=false;
                if(prepared)video.seekTo(bar.getProgress());
            }
        });
        if(!live){
            video.setOnClickListener(v->showVideoChrome(videoChrome==null||videoChrome.getVisibility()!=View.VISIBLE));
        }
        area.post(this::positionVideo);

        LinearLayout mediaActions=column();
        LinearLayout primaryActions=row();
        Button fullscreenButton=textAction("전체화면");
        displayModeButton=fullscreenButton;
        AppleStyle.quietAction(fullscreenButton,true);
        fullscreenButton.setTextColor(AppleStyle.ACCENT);
        LogosIcons.start(fullscreenButton, LogosIcons.Icon.FULLSCREEN);
        fullscreenButton.setContentDescription("전체화면으로 보기");
        fullscreenButton.setOnClickListener(v->{if(audioOnly)toggleAudio();else enterFullscreen();});
        if(!live)fullscreenButton.setVisibility(View.GONE);
        Button toggle=AppleStyle.button(this,"재생",true);
        playbackToggle=toggle;
        LogosIcons.start(toggle,LogosIcons.Icon.PLAY);
        toggle.setEnabled(false);
        toggle.setOnClickListener(v->togglePlayback());
        if(!live)toggle.setVisibility(View.GONE);
        addSpacedButton(primaryActions,toggle);
        addSpacedButton(primaryActions,fullscreenButton);
        mediaActions.addView(primaryActions,new LinearLayout.LayoutParams(-1,-2));

        LinearLayout playbackControls=row();
        playbackActions=playbackControls;
        if(AppSettings.enabled(this,AppSettings.PIP_BUTTON)){
            Button pip=button("작은 화면");
            pagePipButton=pip;
            LogosIcons.start(pip, LogosIcons.Icon.PIP);
            pip.setOnClickListener(v->enterPip());
            if(!live)pip.setVisibility(View.GONE);
            addSpacedButton(playbackControls,pip);
        }
        Button listen=button("듣기 모드");
        listen.setContentDescription("듣기 모드로 전환");
        LogosIcons.start(listen, LogosIcons.Icon.HEADPHONES);
        audioOnlyButton=listen;
        listen.setOnClickListener(v->toggleAudio());
        if(live)addSpacedButton(playbackControls,listen);
        else{
            AppleStyle.quietAction(listen,false);
            listen.setTextColor(AppleStyle.ACCENT);
            listen.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
            playbackControls.addView(listen,new LinearLayout.LayoutParams(-1,dp(48)));
        }
        addRow(mediaActions,playbackControls,2);
        addRow(root,mediaActions,12);

        LinearLayout recordCard=column();
        recordCard.setPadding(dp(14),dp(14),dp(14),dp(12));
        recordCard.setBackground(AppleStyle.rounded(this,AppleStyle.SURFACE,16));
        recorderActions=recordCard;
        TextView recordTitle=AppleStyle.label(this,"녹화",13,AppleStyle.SECONDARY,true);
        recordCard.addView(recordTitle);
        recordAction=button("영상 녹화");
        styleSheetButton(recordAction);
        recordAction.setOnClickListener(v->{
            if(RecordingService.activeNow)showRecordMenu();else toggleRecord(false);
        });
        recordCard.addView(recordAction,sheetButton());
        recordAudio=button("음성 녹음");
        styleSheetButton(recordAudio);
        LogosIcons.start(recordAudio, LogosIcons.Icon.MIC);
        recordAudio.setOnClickListener(v->toggleRecord(true));
        recordCard.addView(recordAudio,sheetButton());
        recordDiscard=button(RecordingDiscardActivity.LABEL);
        styleSheetButton(recordDiscard);
        recordDiscard.setTextSize(14);
        recordDiscard.setVisibility(View.GONE);
        recordDiscard.setOnClickListener(v->RecordingDiscardActivity.confirm(this,RecordingService.captureToken()));
        recordCard.addView(recordDiscard,sheetButton());
        recordingStatus=text("",13,AppleStyle.SECONDARY,false);
        recordingStatus.setPadding(0,dp(8),0,0);
        recordingStatus.setVisibility(View.GONE);
        recordCard.addView(recordingStatus,new LinearLayout.LayoutParams(-1,-2));
        audioLength=RecordingDurationDialog.audioSetting(this);
        AppleStyle.quietAction(audioLength,false);
        LogosIcons.start(audioLength,LogosIcons.Icon.CLOCK);
        LinearLayout.LayoutParams lengthSize=new LinearLayout.LayoutParams(-2,-2);
        lengthSize.gravity=Gravity.END;
        lengthSize.topMargin=dp(4);
        recordCard.addView(audioLength,lengthSize);
        refreshRecordButtons();
        addRow(root,recordCard,16);
        if(!live&&(uri.startsWith("https://")||uri.startsWith("http://"))){
            LinearLayout downloadCard=column();
            downloadCard.setPadding(dp(14),dp(14),dp(14),dp(12));
            downloadCard.setBackground(AppleStyle.rounded(this,AppleStyle.SURFACE,16));
            downloadActions=downloadCard;
            TextView downloadTitle=AppleStyle.label(this,"영상 받기",13,AppleStyle.SECONDARY,true);
            downloadCard.addView(downloadTitle);
            addDownloadButton(downloadCard,false);
            addDownloadButton(downloadCard,true);
            addRow(root,downloadCard,12);
        }
        if(audioOnly)applyListeningMode();

        fullscreen=new FullscreenPlayer(this,frame,scroller,video,new FullscreenPlayer.Host(){
            public MediaController.MediaPlayerControl player(){return video;}
            // The session plays through Media3 ExoPlayer, not a MediaPlayer.
            public MediaPlayer mediaPlayer(){return null;}
            public int videoWidth(){
                PlaybackSessionService session=PlaybackSessionService.get();
                return session==null?0:session.getVideoWidth();
            }
            public int videoHeight(){
                PlaybackSessionService session=PlaybackSessionService.get();
                return session==null?0:session.getVideoHeight();
            }
            public boolean supportsSpeed(){return PlaybackSessionService.get()!=null;}
            public float currentSpeed(){
                PlaybackSessionService session=PlaybackSessionService.get();
                return session==null?1f:session.getSpeed();
            }
            public boolean setPlaybackSpeed(float speed){
                PlaybackSessionService session=PlaybackSessionService.get();
                return session!=null&&session.isPlaying()&&session.setSpeed(speed);
            }
            public boolean isLive(){return live;}
            public String title(){return title;}
            public boolean hasRecordingActions(){return true;}
            public void togglePlayback(){MobilePlayerActivity.this.togglePlayback();}
            public void openPip(){enterPip();}
            public void toggleListening(){toggleAudio();}
            public void recordVideo(){
                if(RecordingService.activeNow)showRecordMenu();else toggleRecord(false);
            }
            public void recordAudio(){
                if(RecordingService.activeNow)showRecordMenu();else toggleRecord(true);
            }
            public void moreOptions(){showPlayerMenu();}
            public void restoreVideoPosition(){if(videoFrame!=null)videoFrame.post(()->positionVideo());}
        });
        PlaybackDragMotion sizeMotion=fullscreen.sizeMotion();
        PlaybackSizeGesture videoGesture=new PlaybackSizeGesture(sizeMotion,()->{
            PlaybackSessionService.trace("PLAYER_TO_FULLSCREEN","cause=gesture drag-up");
            enterFullscreen();
            if(fullscreen.isActive())sizeMotion.arrive(-1);
        },()->returnToCatalog("gesture drag-down"));
        video.setOnTouchListener(videoGesture);
        // 5.26.86+ puts a full-size clickable transport (videoChrome) over the video and shows it
        // when playback starts, so it swallowed every drag. Route its background touches to the
        // same size gesture; its buttons/seek bar still receive their own touches first.
        if(videoChrome!=null)videoChrome.setOnTouchListener(videoGesture);
        PlaybackSizeGesture listenGesture=new PlaybackSizeGesture(sizeMotion,null,()->returnToCatalog("gesture drag-down (listening title)"));
        playbackTitle.setOnTouchListener((v,event)->audioOnly&&listenGesture.onTouch(v,event));

        if("off".equals(AppSettings.autoRecord(this))==false && live && !isCtsLive() && uri.startsWith("http")){
            String recordingSource=uri;
            handler.postDelayed(()->{
                if(isFinishing()||RecordingService.activeNow||!live||!recordingSource.equals(uri))return;
                String mode=AppSettings.autoRecord(this);
                if("audio".equals(mode))startRecord(true);
                else if("video".equals(mode))startRecord(false);
            },1700);
        }
    }

    private void styleSheetButton(Button button){
        AppleStyle.quietAction(button,false);
        button.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
        button.setTextColor(AppleStyle.INK);
        button.setTextSize(15);
    }
    private LinearLayout.LayoutParams sheetButton(){
        return new LinearLayout.LayoutParams(-1,dp(48));
    }
    private void addDownloadButton(LinearLayout row,boolean audio){
        String label=audio?"음성 받기":"영상 받기";
        Button button=button(label);
        button.setContentDescription(label);
        styleSheetButton(button);
        LogosIcons.start(button, LogosIcons.Icon.DOWNLOAD);
        button.setOnClickListener(v->toast(OfflineDownloadService.request(this,uri,
            downloadTitle==null||downloadTitle.isEmpty()?title:downloadTitle,sourceDate,
            downloadThumbnail,downloadId,downloadAlt,audio)));
        row.addView(button,sheetButton());
    }
    private LinearLayout.LayoutParams videoLayout(){
        boolean landscape=getResources().getConfiguration().orientation==Configuration.ORIENTATION_LANDSCAPE;
        int width=getResources().getDisplayMetrics().widthPixels;
        int height=landscape?Math.min(dp(390),getResources().getDisplayMetrics().heightPixels-dp(105)):width*9/16;
        originalVideoHeight=Math.max(dp(160),height);
        LinearLayout.LayoutParams params=new LinearLayout.LayoutParams(-1,originalVideoHeight);
        if(!landscape)params.setMargins(-root.getPaddingLeft(),0,-root.getPaddingRight(),0);
        return params;
    }
    /** One transport on the video. The stock MediaController is a second window and drifts off the picture. */
    private void buildVideoChrome(){
        videoChrome=new FrameLayout(this);
        videoChrome.setVisibility(View.GONE);
        videoChrome.setOnClickListener(v->showVideoChrome(false));
        phoneColumn.addView(videoChrome,new FrameLayout.LayoutParams(-1,dp(220)));
        LinearLayout center=new LinearLayout(this);
        center.setGravity(Gravity.CENTER);
        center.setClickable(true);
        center.setPadding(dp(6),dp(2),dp(6),dp(2));
        center.setBackground(AppleStyle.rounded(this,0xb3101218,28));
        chromeRewind=chromeIcon(LogosIcons.Icon.UNDO,"10초 뒤로");
        chromeRewind.setOnClickListener(v->skipBy(-10000));
        chromePlay=chromeIcon(LogosIcons.Icon.PLAY,"재생");
        chromePlay.setOnClickListener(v->{togglePlayback();showVideoChrome(true);});
        chromeForward=chromeIcon(LogosIcons.Icon.REDO,"10초 앞으로");
        chromeForward.setOnClickListener(v->skipBy(10000));
        center.addView(chromeRewind);
        center.addView(chromePlay);
        center.addView(chromeForward);
        videoChrome.addView(center,new FrameLayout.LayoutParams(-2,-2,Gravity.CENTER));
        chromeTimeline=new LinearLayout(this);
        chromeTimeline.setGravity(Gravity.CENTER_VERTICAL);
        chromeTimeline.setClickable(true);
        chromeTimeline.setPadding(dp(10),dp(2),dp(6),dp(2));
        chromeTimeline.setBackground(AppleStyle.rounded(this,0xcc101218,18));
        chromePosition=chromeTime("00:00");
        chromeDuration=chromeTime("00:00");
        chromeSeek=new SeekBar(this);
        chromeSeek.setContentDescription("영상 재생 위치");
        chromeSeek.setProgressTintList(android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT));
        chromeSeek.setThumbTintList(android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT));
        chromeSeek.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar bar){
                draggingChromeSeek=true;
                handler.removeCallbacks(hideVideoChrome);
            }
            public void onProgressChanged(SeekBar bar,int position,boolean user){
                if(user)chromePosition.setText(FullscreenPlayer.format(position));
            }
            public void onStopTrackingTouch(SeekBar bar){
                draggingChromeSeek=false;
                if(prepared&&video!=null)video.seekTo(bar.getProgress());
                showVideoChrome(true);
            }
        });
        chromeTimeline.addView(chromePosition);
        chromeTimeline.addView(chromeSeek,new LinearLayout.LayoutParams(0,dp(48),1));
        chromeTimeline.addView(chromeDuration);
        ImageButton full=chromeIcon(LogosIcons.Icon.FULLSCREEN,"전체화면");
        full.setOnClickListener(v->enterFullscreen());
        chromeTimeline.addView(full);
        if(AppSettings.enabled(this,AppSettings.PIP_BUTTON)){
            ImageButton pip=chromeIcon(LogosIcons.Icon.PIP,"작은 화면");
            pip.setOnClickListener(v->enterPip());
            chromeTimeline.addView(pip);
        }
        FrameLayout.LayoutParams timeline=new FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM);
        timeline.leftMargin=dp(10);
        timeline.rightMargin=dp(10);
        timeline.bottomMargin=dp(10);
        videoChrome.addView(chromeTimeline,timeline);
    }
    private ImageButton chromeIcon(LogosIcons.Icon icon,String description){
        ImageButton button=LogosIcons.button(this,icon,description);
        button.setBackgroundColor(Color.TRANSPARENT);
        button.setImageTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
        return button;
    }
    private TextView chromeTime(String value){
        TextView time=text(value,12,Color.WHITE,false);
        time.setTypeface(Typeface.MONOSPACE);
        return time;
    }
    private void showVideoChrome(boolean show){
        if(videoChrome==null)return;
        handler.removeCallbacks(hideVideoChrome);
        boolean allow=show&&!live&&!audioOnly&&!inPip&&(fullscreen==null||!fullscreen.isActive());
        videoChrome.setVisibility(allow?View.VISIBLE:View.GONE);
        if(!allow)return;
        videoChrome.bringToFront();
        refreshVideoChrome();
        handler.postDelayed(hideVideoChrome,4000);
    }
    private void refreshVideoChrome(){
        if(chromeSeek==null||video==null||videoChrome==null||videoChrome.getVisibility()!=View.VISIBLE)return;
        boolean playing=prepared&&video.isPlaying();
        LogosIcons.show(chromePlay,playing?LogosIcons.Icon.PAUSE:LogosIcons.Icon.PLAY);
        chromePlay.setContentDescription(playing?"일시정지":"재생");
        int duration=prepared?Math.max(0,video.getDuration()):0;
        boolean canSeek=duration>0;
        chromeSeek.setEnabled(canSeek);
        chromeDuration.setText(canSeek?FullscreenPlayer.format(duration):"00:00");
        if(!draggingChromeSeek){
            int position=canSeek?Math.min(duration,Math.max(0,video.getCurrentPosition())):0;
            chromeSeek.setMax(Math.max(1,duration));
            chromeSeek.setProgress(position);
            chromePosition.setText(FullscreenPlayer.format(position));
        }
    }
    private void skipBy(int delta){
        if(!prepared||video==null)return;
        int duration=Math.max(0,video.getDuration());
        int next=Math.max(0,video.getCurrentPosition()+delta);
        if(duration>0)next=Math.min(duration,next);
        video.seekTo(next);
        refreshPlaybackButton();
        showVideoChrome(true);
    }
    /** Position the continuously mounted video surface over its phone layout slot. */
    private void positionVideo(){
        if(inPip || (fullscreen!=null&&fullscreen.isActive()) ||
           displayRoot==null || videoFrame==null || video==null)return;
        if(videoFrame.getWidth()<=0 || videoFrame.getHeight()<=0)return;
        int[] framePos=new int[2],areaPos=new int[2];
        displayRoot.getLocationInWindow(framePos);
        videoFrame.getLocationInWindow(areaPos);
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(
            videoFrame.getWidth(),videoFrame.getHeight());
        lp.leftMargin=areaPos[0]-framePos[0];
        lp.topMargin=areaPos[1]-framePos[1];
        video.setLayoutParams(lp);
        if(videoChrome!=null){
            FrameLayout.LayoutParams chrome=new FrameLayout.LayoutParams(lp.width,lp.height);
            chrome.leftMargin=lp.leftMargin;
            chrome.topMargin=lp.topMargin;
            videoChrome.setLayoutParams(chrome);
        }
    }

    private void startVideo(){
        prepared=false;
        refreshPlaybackButton();
        if(!PlaybackSource.supported(uri)){
            showProblem("이 화면에서 영상을 열 수 없어요. 재생 옵션에서 기존 TV 화면으로 열어 보세요.");
            return;
        }
        try{
            clearProblem();
            video.setSessionDetails(title,live);
            video.setOnPreparedListener(mp->{
                prepared=true;
                PlaybackSessionService service=PlaybackSessionService.get();
                userPaused=service!=null&&service.isPausedByUser();
                if(!userPaused)video.setContentDescription("영상 계속 재생 중");
                clearProblem();
                refreshPlaybackButton();
                if(!live&&!audioOnly)showVideoChrome(true);
                if(audioOnly)applyListeningMode();
                else refreshPipParams();
                // PlaybackSessionService started the stream. Do not call
                // start()/seekTo() here: returning from PIP must not rewind.
            });
            video.setOnErrorListener((mp,what,extra)->{
                prepared=false;
                refreshPlaybackButton();
                showProblem(isCtsLive()?"CTS 방송을 열지 못했어요. 잠시 후 다시 시도해 주세요.":
                    "방송에 다시 연결하고 있어요…");
                return true;
            });
            video.setOnCompletionListener(mp->{
                showProblem(live?"라이브 연결 재시도 중…":"영상 재생이 끝났어요");
                if(!live)beginAutoplay(mp);
            });
            video.setVideoURI(Uri.parse(uri),live?null:sermonResumeKey);
        }catch(Exception e){
            AppLog.e("LogosboxPlayer","Video failed to open",e);
            showProblem("영상을 열지 못했어요. 인터넷 연결을 확인해 주세요.");
        }
    }

    private boolean replayControlsAllowed(){
        if(appPaused||inPip||pipTransition||audioOnly||isFinishing()||userStopped||!hasWindowFocus()||
                (Build.VERSION.SDK_INT>=26&&isInPictureInPictureMode()))return false;
        PowerManager power=(PowerManager)getSystemService(POWER_SERVICE);
        PlaybackSessionService session=PlaybackSessionService.get();
        return power!=null&&power.isInteractive()&&session!=null&&!session.isListeningMode();
    }

    private Intent nextReplay(){
        Intent current=getIntent();
        String group=current.getStringExtra("replay_group");
        String preferred=current.getStringExtra("replay_next_url");
        try{
            JSONArray videos=group==null?new JSONArray():new JSONArray(group);
            int index=ReplayAutoplay.nextIndex(uri,preferred,current.getIntExtra("replay_index",-1),videos.length(),i->{
                JSONObject item=videos.optJSONObject(i);
                return item==null?null:item.optString("url","");
            });
            if(index==ReplayAutoplay.NONE)return null;
            JSONObject item=index==ReplayAutoplay.PREFERRED?new JSONObject()
                .put("url",preferred).put("title",current.getStringExtra("replay_next_title"))
                .put("seq",current.getStringExtra("replay_next_seq")):videos.getJSONObject(index);
            if(item.optString("title","").trim().isEmpty())item.put("title","다음 영상");
            return MobileHomeActivity.videoIntent(this,MobilePlayerActivity.class,item,
                current.getStringExtra("play_key"),group,index);
        }catch(Exception error){
            AppLog.w("LogosboxPlayer","Cannot open next replay",error);
            return null;
        }
    }

    private void beginAutoplay(Object media){
        cancelAutoplay();
        if(!replayControlsAllowed())return;
        PlaybackSessionService session=PlaybackSessionService.get();
        if(!session.isCurrentSource(uri)||session.getMedia()!=media)return;
        pendingReplay=nextReplay();
        if(pendingReplay==null)return;
        completedMedia=media;
        autoplay.schedule(SystemClock.elapsedRealtime());
        tickAutoplay();
    }

    private void tickAutoplay(){
        PlaybackSessionService session=PlaybackSessionService.get();
        boolean eligible=pendingReplay!=null&&replayControlsAllowed()&&session.isCurrentSource(uri)&&
            session.getMedia()==completedMedia&&!session.isPlaying();
        int seconds=autoplay.remainingSeconds(SystemClock.elapsedRealtime(),eligible);
        if(seconds==ReplayAutoplay.NONE){cancelAutoplay();return;}
        if(seconds==0){switchVideo(pendingReplay,getIntent());return;}
        if(cancelReplay==null){
            cancelReplay=AppleStyle.button(this,"취소",true);
            cancelReplay.setGravity(Gravity.CENTER);
            cancelReplay.setSingleLine(false);
            cancelReplay.setMaxWidth(dp(340));
            cancelReplay.setPadding(dp(16),dp(10),dp(16),dp(10));
            cancelReplay.setOnClickListener(v->cancelAutoplay());
            FrameLayout.LayoutParams centered=new FrameLayout.LayoutParams(-2,-2,Gravity.CENTER);
            centered.setMargins(dp(16),0,dp(16),0);
            displayRoot.addView(cancelReplay,centered);
        }
        String nextTitle=pendingReplay.getStringExtra("offline_title");
        int width=Math.min(cancelReplay.getMaxWidth(),displayRoot.getWidth()-dp(32))-dp(32);
        CharSequence fitted=TextUtils.ellipsize(nextTitle.replace('\n',' ').replace('\r',' '),
            cancelReplay.getPaint(),Math.max(0,width),TextUtils.TruncateAt.END);
        String message=seconds+"초 뒤 다음 영상이 재생돼요";
        cancelReplay.setText(message+"\n"+fitted+"\n취소");
        cancelReplay.setContentDescription(message+". "+nextTitle+". 자동 재생 취소");
        cancelReplay.setVisibility(View.VISIBLE);
        handler.postDelayed(autoplayTick,1000);
    }

    private void cancelAutoplay(){
        handler.removeCallbacks(autoplayTick);
        autoplay.cancel();
        pendingReplay=null;
        completedMedia=null;
        if(cancelReplay!=null)cancelReplay.setVisibility(View.GONE);
    }

    private void refreshPreviousReplay(){
        boolean show=false;
        if(previousReplay!=null&&replayControlsAllowed()){
            PlaybackSessionService session=PlaybackSessionService.get();
            if(session.isCurrentSource(uri)){
                nextReplayStarted|=session.hasRenderedVideo();
                show=nextReplayStarted;
            }
        }
        if(show&&previousReplayButton==null){
            previousReplayButton=AppleStyle.button(this,"이전 영상",true);
            previousReplayButton.setOnClickListener(v->{
                if(previousReplay!=null&&replayControlsAllowed())switchVideo(previousReplay,null);
            });
            FrameLayout.LayoutParams corner=new FrameLayout.LayoutParams(-2,-2,Gravity.TOP|Gravity.END);
            corner.topMargin=dp(64);
            corner.setMarginEnd(dp(16));
            displayRoot.addView(previousReplayButton,corner);
        }
        if(previousReplayButton!=null)previousReplayButton.setVisibility(show?View.VISIBLE:View.GONE);
    }
    private void requestNotificationPermission(){
        if(Build.VERSION.SDK_INT>=33 &&
            checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=
                android.content.pm.PackageManager.PERMISSION_GRANTED){
            requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},5005);
        }
    }

    private void openOriginalPlayer(){
        try{
            Intent original=new Intent(this,Class.forName(
                "yonsei_church.yonsei.tv.view.playback.activity.PlaybackActivity"));
            original.putExtras(getIntent());
            LogosMotion.start(this,original);
            // The user deliberately switched playback engines. Stop the
            // previous foreground player to avoid duplicate audio streams.
            PlaybackSessionService.command(this,PlaybackSessionService.ACTION_STOP);
        }catch(Exception e){Toast.makeText(this,"기존 TV 화면을 열지 못했어요",Toast.LENGTH_SHORT).show();}
    }
    private boolean canRecord(boolean voice){
        if(!AppSettings.enabled(this,voice?AppSettings.AUDIO_RECORD:AppSettings.VIDEO_RECORD)){
            toast("설정에서 해당 녹화 기능이 꺼져 있어요");return false;
        }
        if(!AppSettings.wifiAllowed(this)){
            toast("Wi-Fi 전용 녹화가 켜져 있어요");return false;
        }
        if(!uri.startsWith("http")){toast("영상 주소를 가져오지 못했어요");return false;}
        return true;
    }
    private void startRecord(boolean voice){
        if(!canRecord(voice))return;
        Intent intent=new Intent(this,RecordingService.class);
        intent.setAction(RecordingService.ACTION_START);
        intent.putExtra(RecordingService.EXTRA_URL,uri);
        intent.putExtra(RecordingService.EXTRA_IS_LIVE,live);
        intent.putExtra(RecordingService.EXTRA_MODE,
            voice?RecordingService.MODE_AUDIO:"video");
        if(ForegroundServiceStarts.launch(this,intent))
            toast(voice?"녹음을 시작하고 있어요":"녹화를 시작하고 있어요");
        else{
            AppLog.e("LogosboxPlayer","Recording start denied");
            toast(voice?"녹음을 시작하지 못했어요. 다시 시도해 주세요.":"녹화를 시작하지 못했어요. 다시 시도해 주세요.");
        }
    }
    private void toggleRecord(boolean voice){
        if(RecordingService.activeNow){
            if(RecordingService.finishingNow){toast(RecordingService.finishingLabel());return;}
            long token=RecordingService.captureToken();
            if(RecordingService.recordingAudioNow!=voice){
                toast("진행 중인 녹화를 먼저 종료해 주세요");return;
            }
            if(RecordingDiscardActivity.request(this,token,false))
                toast("파일을 저장하고 있어요. 완료되면 보관함에서 확인할 수 있어요");
            return;
        }
        startRecord(voice);
    }
    /** Listening mode preserves the same foreground MediaPlayer and playback position. */
    private void toggleAudio(){
        if(!audioOnly&&!AppSettings.enabled(this,AppSettings.BACKGROUND_AUDIO)){
            toast("설정에서 화면 꺼짐 음성 재생이 꺼져 있어요");return;
        }
        audioOnly=!audioOnly;
        PlaybackSessionService.trace(audioOnly?"LISTEN_ENTER_REQUEST":"LISTEN_EXIT_REQUEST","cause=button/toggle");
        applyListeningMode();
    }
    private void applyListeningMode(){
        if(audioOnly)cancelAutoplay();
        if(!inPip&&(fullscreen==null||!fullscreen.isActive()))AppleStyle.applySystemBars(this);
        if(audioOnly)clearMiniHandoff();
        if(audioOnly)showVideoChrome(false);
        if(playbackToggle!=null)playbackToggle.setVisibility(audioOnly||live?View.VISIBLE:View.GONE);
        playerHeading.setText(audioOnly?"듣기 모드":live?"라이브 방송":"영상 재생");
        displayModeButton.setText(audioOnly?"영상으로 돌아가기":"전체화면");
        displayModeButton.setContentDescription(audioOnly?"영상으로 돌아가기":"전체화면으로 보기");
        LogosIcons.start(displayModeButton,audioOnly?LogosIcons.Icon.PLAY:LogosIcons.Icon.FULLSCREEN);
        displayModeButton.setVisibility(audioOnly||live?View.VISIBLE:View.GONE);
        if(pagePipButton!=null)pagePipButton.setVisibility(live&&!audioOnly?View.VISIBLE:View.GONE);
        videoFrame.setVisibility(audioOnly?View.GONE:View.VISIBLE);
        listenTimeline.setVisibility(audioOnly&&!live?View.VISIBLE:View.GONE);
        syncOptionalControls();
        if(video!=null){
            video.setKeepScreenOn(!audioOnly);
            video.setVisibility(audioOnly?View.INVISIBLE:View.VISIBLE);
            PlaybackSessionService playback=PlaybackSessionService.get();
            if(playback!=null){
                playback.setListeningMode(audioOnly);
                if(audioOnly)playback.attach(null);
                else if(video.hasSurface())playback.attach(video.getHolder());
            }
        }
        if(prepared)clearProblem();
        refreshPlaybackButton();
        refreshPipParams();
        refreshPreviousReplay();
    }
    public static void closeFromPip(){
        MobilePlayerActivity player=currentPlayer.get();
        if(player!=null)player.runOnUiThread(()->{
            player.userStopped=true;
            try{player.finishAndRemoveTask();}catch(Exception ex){player.finish();}
        });
    }
    static void listenFromPip(){
        MobilePlayerActivity player=currentPlayer.get();
        if(player==null)return;
        player.runOnUiThread(()->{
            if(!(player.inPip || (Build.VERSION.SDK_INT>=26&&player.isInPictureInPictureMode())))return;
            PlaybackSessionService.trace("LISTEN_ENTER_REQUEST","cause=PiP listen action");
            player.keepAudioFromPip=true;
            player.pipExitPending=false;
            player.audioOnly=true;
            player.applyListeningMode();
            player.finish();
        });
    }
    static boolean hasActivePip(){
        MobilePlayerActivity player=currentPlayer.get();
        return player!=null&&!player.isFinishing()&&(player.inPip||player.pipTransition||
            (Build.VERSION.SDK_INT>=26&&player.isInPictureInPictureMode()));
    }
    private PendingIntent pipCommand(String action,int request){
        Intent i=new Intent(this,PlaybackSessionService.class);
        i.setAction(action);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        return PendingIntent.getService(this,request,i,flags);
    }
    private PictureInPictureParams pipParams(boolean automatic){
        PictureInPictureParams.Builder b=new PictureInPictureParams.Builder()
            .setAspectRatio(new Rational(16,9));
        RemoteAction playPause=new RemoteAction(
            Icon.createWithResource(this,android.R.drawable.ic_media_play),
            "재생·일시정지","재생·일시정지",
            pipCommand(PlaybackSessionService.ACTION_TOGGLE,9811));
        RemoteAction stop=new RemoteAction(
            Icon.createWithResource(this,android.R.drawable.ic_menu_close_clear_cancel),
            "재생 종료","재생 종료",
            pipCommand(PlaybackSessionService.ACTION_STOP,9812));
        RemoteAction listen=new RemoteAction(
            Icon.createWithResource(this,android.R.drawable.ic_lock_silent_mode_off),
            "듣기 모드","작은 화면을 닫고 듣기 모드로 전환",
            pipCommand(PlaybackSessionService.ACTION_PIP_LISTEN,9814));
        b.setActions(Arrays.asList(playPause,listen,stop));
        if(video!=null&&!audioOnly&&video.getWidth()>0&&video.getHeight()>0){
            int[] position=new int[2];
            video.getLocationInWindow(position);
            if(position[0]>=0&&position[1]>=0)
                b.setSourceRectHint(new Rect(position[0],position[1],
                    position[0]+video.getWidth(),position[1]+video.getHeight()));
        }
        if(Build.VERSION.SDK_INT>=31){
            b.setSeamlessResizeEnabled(true);
            b.setAutoEnterEnabled(automatic&&!audioOnly&&!userStopped&&prepared&&
                video!=null&&video.isPlaying());
        }
        if(Build.VERSION.SDK_INT>=33){
            Intent closeIntent=new Intent(this,PipCloseReceiver.class);
            closeIntent.setAction("com.church.recordmod.CLOSE_PIP");
            int flags=PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE;
            PendingIntent intent=PendingIntent.getBroadcast(this,9813,closeIntent,flags);
            b.setCloseAction(new RemoteAction(
                Icon.createWithResource(this,android.R.drawable.ic_menu_close_clear_cancel),
                "작은 화면 닫기","작은 화면을 닫고 재생을 종료해요",intent));
        }
        return b.build();
    }
    private void refreshPipParams(){
        if(Build.VERSION.SDK_INT<26||userStopped)return;
        try{
            setPictureInPictureParams(pipParams(
                AppSettings.enabled(this,AppSettings.PIP_HOME)));
        }catch(Exception ignored){}
    }
    private void showRecordMenu(){
        if(RecordingService.activeNow){
            if(RecordingService.finishingNow){toast(RecordingService.finishingLabel());return;}
            long token=RecordingService.captureToken();
            new android.app.AlertDialog.Builder(this)
                .setTitle(RecordingService.recordingAudioNow?"음성 녹음 상태":"영상 녹화 상태")
                .setMessage(RecordingService.publicStatus())
                .setNegativeButton(RecordingService.recordingAudioNow?"계속 녹음":"계속 녹화",null)
                .setNeutralButton(RecordingDiscardActivity.LABEL,(d,w)->RecordingDiscardActivity.confirm(this,token))
                .setPositiveButton("중지하고 저장",(d,w)->
                    RecordingDiscardActivity.request(this,token,false))
                .show();
            return;
        }
        final boolean videoAllowed=AppSettings.enabled(this,AppSettings.VIDEO_RECORD);
        final boolean audioAllowed=AppSettings.enabled(this,AppSettings.AUDIO_RECORD);
        final String[] choices={
            live?"라이브 영상 녹화":"영상 녹화",
            live?"라이브 음성 녹음":"음성 녹음"
        };
        new android.app.AlertDialog.Builder(this)
            .setTitle(live?"라이브 녹화":"영상 녹화·녹음")
            .setItems(choices,(dialog,which)->{
                if(which==0&&videoAllowed)toggleRecord(false);
                else if(which==1&&audioAllowed)toggleRecord(true);
                else toast("설정에서 해당 녹화 기능을 켜 주세요");
            })
            .setNegativeButton("취소",null).show();
    }
    private void showPlayerMenu(){
        String[] items=live?new String[]{"화면 회전","기존 TV 화면으로 열기","재생 설정","재생 종료"}:
            new String[]{"화면 회전","10초 뒤로","기존 TV 화면으로 열기","재생 설정","재생 종료"};
        new android.app.AlertDialog.Builder(this)
            .setTitle("재생 옵션")
            .setItems(items,(dialog,which)->{
                if(live&&which>0)which++;
                if(which==0)AppSettings.switchOrientation(this);
                else if(which==1){
                    if(video!=null)video.seekTo(Math.max(0,video.getCurrentPosition()-10000));
                }else if(which==2)openOriginalPlayer();
                else if(which==3)navigateTo(new Intent(this,SettingsActivity.class));
                else if(which==4)new android.app.AlertDialog.Builder(this)
                    .setTitle("재생을 종료할까요?")
                    .setMessage("재생 중인 영상이 완전히 종료돼요. 녹화 중인 파일 저장에는 영향을 주지 않아요.")
                    .setNegativeButton("취소",null)
                    .setPositiveButton("재생 종료",(d,w)->{
                        userStopped=true;
                        PlaybackSessionService.command(this,PlaybackSessionService.ACTION_STOP);
                        finish();
                    }).show();
            }).setNegativeButton("닫기",null).show();
    }
    private void navigateTo(Intent target){
        openingSettings=true;
        if(Build.VERSION.SDK_INT>=31)
            try{setPictureInPictureParams(pipParams(false));}catch(Exception ignored){}
        // Return to the existing Logosbox task. REORDER_TO_FRONT could bring
        // a stale Activity from a detached PiP task to the top.
        target.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        try{LogosMotion.start(this,target);}
        catch(Exception error){toast("화면을 열지 못했어요.");}
    }
    private void returnToCatalog(String cause){
        PlaybackSessionService.trace("PLAYER_TO_MINI_OR_CATALOG","cause="+cause+" inPip="+inPip+" audioOnly="+audioOnly);
        // Back must remain within Logosbox. Do not automatically enter PiP.
        openingSettings=true;
        if(Build.VERSION.SDK_INT>=31)
            try{setPictureInPictureParams(pipParams(false));}
            catch(Exception ignored){}
        LogosNavigation.backOrHome(this);
    }
    private void enterFullscreen(){
        if(audioOnly){toast("영상으로 돌아간 뒤 전체화면을 열어 주세요");return;}
        clearMiniHandoff();
        if(fullscreen!=null)fullscreen.enter();
        showVideoChrome(false);
    }
    private void showProblem(String message){
        status.setText(message);
        status.setVisibility(View.VISIBLE);
    }
    private void clearProblem(){
        status.setText("");
        status.setVisibility(View.GONE);
    }
    private void toast(String msg){Toast.makeText(this,msg,Toast.LENGTH_SHORT).show();}

    @Override public void onBackPressed(){
        if(fullscreen!=null&&fullscreen.isActive()){
            PlaybackSessionService.trace("FULLSCREEN_EXIT","cause=system back");
            fullscreen.exit();return;
        }
        returnToCatalog("system back");
    }

    @Override protected void onNewIntent(Intent intent){
        super.onNewIntent(intent);
        if(intent==null)return;
        switchVideo(intent,null);
    }

    private void switchVideo(Intent intent,Intent previous){
        cancelAutoplay();
        String was=uri;
        setIntent(intent);
        identifyVideo();
        if(!uri.equals(was)){
            previousReplay=previous;
            nextReplayStarted=false;
            userStopped=false;
            userPaused=false;
            audioOnly=false;
            applyListeningMode();
            if(playbackTitle!=null)playbackTitle.setText(title);
            startVideo();
        }else{
            PlaybackSessionService session=PlaybackSessionService.get();
            if(session!=null)userPaused=session.isPausedByUser();
        }
    }

    @Override public void onWindowFocusChanged(boolean hasFocus){
        super.onWindowFocusChanged(hasFocus);
        if(!hasFocus)cancelAutoplay();
        refreshPreviousReplay();
    }

    private void enterPip(){
        if(Build.VERSION.SDK_INT<26){toast("이 기기는 작은 화면을 지원하지 않아요");return;}
        if(!AppSettings.enabled(this,AppSettings.PIP_BUTTON)){toast("설정에서 작은 화면 버튼을 켜 주세요");return;}
        if(audioOnly){toast("듣기 모드에서는 작은 화면이 필요하지 않아요");return;}
        if(inPip)return;
        cancelAutoplay();
        PlaybackSessionService.trace("PIP_ENTER_REQUEST","cause=PiP button");
        try{
            boolean success=enterPictureInPictureMode(pipParams(false));
            if(!success)toast("작은 화면을 열지 못했어요");
        }catch(Exception e){toast("작은 화면 권한을 확인해 주세요");}
    }
    @Override protected void onUserLeaveHint(){
        super.onUserLeaveHint();
        if(openingSettings){openingSettings=false;return;}
        if(audioOnly||userStopped||inPip||
            (Build.VERSION.SDK_INT>=26&&isInPictureInPictureMode()))return;
        // Auto-enter is armed for the next gesture. This leave still enters explicitly,
        // including Android 12+ where KEYCODE_HOME does not wait for the next transition.
        if(Build.VERSION.SDK_INT>=31)refreshPipParams();
        if(Build.VERSION.SDK_INT>=26&&prepared&&video!=null&&video.isPlaying()&&
            AppSettings.enabled(this,AppSettings.PIP_HOME)){
            PlaybackSessionService.trace("PIP_ENTER_REQUEST","cause=user-leave-hint (home)");
            try{pipTransition=enterPictureInPictureMode(pipParams(false));}
            catch(Exception ignored){pipTransition=false;}
        }
    }
    @Override public void onPictureInPictureModeChanged(boolean pip,Configuration conf){
        super.onPictureInPictureModeChanged(pip,conf);
        PlaybackSessionService.trace(pip?"PIP_ENTERED":"PIP_EXITED","cause=system callback live="+live);
        if(pip)clearMiniHandoff();
        if(inPip && !pip && !keepAudioFromPip)pipExitPending=true;
        inPip=pip;
        if(pip)cancelAutoplay();
        pipTransition=false;
        refreshPreviousReplay();
        if(pip)showVideoChrome(false);
        boolean expanded=fullscreen!=null&&fullscreen.isActive();
        if(scroller!=null)scroller.setVisibility(pip||expanded?View.GONE:View.VISIBLE);
        syncOptionalControls();
        if(fullscreen!=null)fullscreen.onPictureInPicture(pip);
        if(video!=null){
            if(pip) {
                FrameLayout.LayoutParams full=new FrameLayout.LayoutParams(-1,-1);
                full.gravity=Gravity.FILL;
                video.setLayoutParams(full);
            }else if(!expanded){
                if(scroller!=null)scroller.post(this::positionVideo);
                else positionVideo();
            }
        }
    }
    /** The SHOW_CONTROLS setting must affect the actual mobile player. */
    private void syncOptionalControls(){
        boolean show=AppSettings.enabled(this,AppSettings.SHOW_CONTROLS)&&!inPip;
        int display=show?View.VISIBLE:View.GONE;
        if(playbackActions!=null)playbackActions.setVisibility(audioOnly?View.GONE:display);
        if(recorderActions!=null)recorderActions.setVisibility(display);
        if(audioLength!=null)RecordingDurationDialog.updateAudioSetting(audioLength);
        if(downloadActions!=null)downloadActions.setVisibility(inPip?View.GONE:View.VISIBLE);
        if(originalFallback!=null)originalFallback.setVisibility(display);
        // The video itself and the settings button remain reachable.
        if(audioOnlyButton!=null && show){
            audioOnlyButton.setEnabled(AppSettings.enabled(this,AppSettings.BACKGROUND_AUDIO));
        }
    }

    @Override public void onResume(){
        super.onResume();
        PlaybackSessionService.trace("PLAYER_SCREEN_RESUME","cause=lifecycle");
        if(AppleStyle.refreshIfChanged(this,renderedDark))return;
        pipExitPending=false;
        appPaused=false;
        openingSettings=false;
        pipTransition=false;
        if(fullscreen==null||!fullscreen.isActive())AppSettings.applyOrientation(this);
        syncOptionalControls();
        handler.removeCallbacks(recorderUi);
        handler.post(recorderUi);
        if(audioOnly)applyListeningMode();
        else refreshPipParams();
        // No audio-only player switch on resume: the foreground stream
        // remains the same object and preserves timestamp automatically.
        PlaybackSessionService session=PlaybackSessionService.get();
        if(session!=null)userPaused=session.isPausedByUser();
    }
    @Override public void onPause(){
        PlaybackSessionService.trace("PLAYER_SCREEN_PAUSE","cause=lifecycle finishing="+isFinishing()+" inPip="+inPip);
        clearMiniHandoff();
        if(!RecordingService.activeNow)handler.removeCallbacks(recorderUi);
        appPaused=true;
        cancelAutoplay();
        refreshPreviousReplay();
        // Never pause() in a lifecycle method: a single foreground MediaPlayer
        // continues through launcher, other apps, settings and screen lock.
        // A user pause or "video end" command is the only explicit pause/stop.
        if(!AppSettings.enabled(this,AppSettings.BACKGROUND_RECORD)&&RecordingService.activeNow){
            Intent stop=new Intent(this,RecordingService.class);
            stop.setAction(RecordingService.ACTION_STOP);
            startService(stop);
        }
        super.onPause();
    }
    private void clearMiniHandoff(){
        if(miniHandoff!=null){miniHandoff.close();miniHandoff=null;}
    }
    @Override protected void onSaveInstanceState(Bundle out){
        if(video!=null && !live)out.putInt("last_video_position",Math.max(0,video.getCurrentPosition()));
        out.putBoolean("listening_mode",audioOnly);
        super.onSaveInstanceState(out);
    }
    @Override public void onConfigurationChanged(Configuration next){
        super.onConfigurationChanged(next);
        if(fullscreen!=null&&fullscreen.isActive()){
            fullscreen.onConfigurationChanged();return;
        }
        if(phoneColumn!=null)FoldableLayout.relayoutShell(this,phoneColumn);
        if(videoFrame!=null && !inPip){
            videoFrame.setLayoutParams(videoLayout());
            videoFrame.post(this::positionVideo);
        }
    }

    @Override public void onDestroy(){
        if(fullscreen!=null)fullscreen.destroy();
        // Closing PiP is explicit exit; expanding PiP clears pipExitPending.
        if(!userStopped && !keepAudioFromPip && isFinishing() && !isChangingConfigurations() &&
           (inPip || pipExitPending))
            PlaybackSessionService.command(this,PlaybackSessionService.ACTION_STOP);
        // Detaching the video surface must NOT destroy the foreground player.
        // The user may be in PiP or returning to the home/settings screen.
        if(video!=null)video.disposeSurface();
        if(currentPlayer.get()==this)currentPlayer.clear();
        handler.removeCallbacksAndMessages(null);
        super.onDestroy();
    }
}
