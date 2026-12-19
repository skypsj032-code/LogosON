package com.church.recordmod;

import android.app.Activity;
import android.app.PictureInPictureParams;
import android.app.PendingIntent;
import android.app.RemoteAction;
import android.graphics.Rect;
import android.graphics.drawable.Icon;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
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
import android.widget.ImageView;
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
    private ImageButton playbackToggle;
    private View displayModeButton,pagePipButton;
    private View audioOnlyButton;
    // A ambient (2026-12): backdrop, video badges, transport, next card, sticky record bar.
    private ImageView ambientArt;
    private View ambientShade;
    private FrameLayout videoBadges,listenArt;
    private LinearLayout liveChip,recChip,endedChip;
    private TextView recChipText,sourceLine,recordTimer;
    private ImageView listenPoster;
    private AmbientViews.WaveBars listenWave;
    private LinearLayout transportRow,secondaryRow,bottomBar,recordHeader;
    private ImageButton rewindButton,forwardButton;
    private Button watchVideoButton;
    private AmbientViews.ProgressRing recordRing;
    private LinearLayout nextCard;
    private FrameLayout nextTile;
    private ImageView nextThumb;
    private View nextAudioTile;
    private AmbientViews.CountdownRing nextRing;
    private TextView nextLabel,nextTitleText;
    private Button nextCancel;
    private Intent previewReplay;
    private String nextThumbUrl;
    private boolean nextDismissed,nextCounting,ended;
    private long nextRingDeadline;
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
            refreshNextCard();
            syncOverlays();
            handler.postDelayed(this,1000);
        }
    };

    private void refreshRecordButtons(){
        if(recordAction==null||recordAudio==null||recordDiscard==null)return;
        boolean active=RecordingService.activeNow;
        String progress=RecordingService.publicStatus();
        boolean saving=active&&RecordingService.finishingNow;
        recordAction.setText(!active?"녹화":saving?RecordingService.finishingLabel():"저장");
        recordAction.setContentDescription(!active?"영상 녹화":saving?RecordingService.finishingLabel():"녹화 중지·저장");
        recordAction.setEnabled(!saving);
        LogosIcons.Icon icon=active?LogosIcons.Icon.STOP:LogosIcons.Icon.RECORD;
        if(recordAction.getTag()!=icon){
            AppleStyle.recordPill(recordAction);
            recordAction.setTag(icon);
        }
        LogosIcons.start(recordAction,icon);
        recordAudio.setVisibility(active||(!live&&!MobileHomeActivity.hasTvEngine())?View.GONE:View.VISIBLE);
        recordDiscard.setVisibility(active&&!saving?View.VISIBLE:View.GONE);
        // One length for video and audio (audio_duration_minutes); hidden while recording.
        boolean captureEnabled=AppSettings.enabled(this,AppSettings.AUDIO_RECORD)||
            AppSettings.enabled(this,AppSettings.VIDEO_RECORD);
        audioLength.setVisibility(!active&&captureEnabled?View.VISIBLE:View.GONE);
        long elapsed=active?RecordingService.captureElapsedMs():0;
        if(recordHeader!=null){
            recordHeader.setVisibility(active?View.VISIBLE:View.GONE);
            recordTimer.setText(clock(elapsed));
            int limit=AppSettings.audioDuration(this);
            recordRing.setFraction(limit<=0?-1f:elapsed/(limit*60000f));
        }
        if(recChip!=null){
            recChip.setVisibility(active?View.VISIBLE:View.GONE);
            recChipText.setText(clock(elapsed));
            recChip.setContentDescription((RecordingService.recordingAudioNow?"녹음 중 ":"녹화 중 ")+clock(elapsed));
        }
        if(recordingStatus!=null){
            recordingStatus.setVisibility(active?View.VISIBLE:View.GONE);
            recordingStatus.setText(saving&&!RecordingService.discardingNow()?
                "저장이 끝나면 보관함에서 확인할 수 있어요":progress);
        }
    }
    private static String clock(long ms){
        long s=Math.max(0,ms)/1000;
        return String.format(java.util.Locale.KOREA,"%02d:%02d:%02d",s/3600,(s/60)%60,s%60);
    }
    private void refreshPlaybackButton(){
        if(playbackToggle==null)return;
        playbackToggle.setEnabled(prepared);
        boolean playing=prepared&&video!=null&&video.isPlaying();
        LogosIcons.Icon wanted=playing?LogosIcons.Icon.PAUSE:LogosIcons.Icon.PLAY;
        if(playbackToggle.getTag()!=wanted){
            boolean animate=playbackToggle.getTag()!=null&&!AppleStyle.animationsOff(this);
            LogosIcons.show(playbackToggle,wanted);
            if(animate){
                playbackToggle.setRotation(-90f);playbackToggle.setAlpha(.4f);
                playbackToggle.animate().rotation(0f).alpha(1f).setDuration(180).start();
            }
        }
        playbackToggle.setContentDescription(playing?"일시정지":"재생");
        if(playing){nextDismissed=false;ended=false;}
        if(listenWave!=null)listenWave.setPlaying(playing&&audioOnly);
        boolean seekable=prepared&&!live&&video!=null&&video.getDuration()>0;
        if(rewindButton!=null){rewindButton.setEnabled(seekable);forwardButton.setEnabled(seekable);}
        if(!live&&listenSeek!=null){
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
        return AppleStyle.label(this,value,size,color,strong);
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
        b.setMinHeight(dp(40));
        b.setPadding(dp(6),dp(7),dp(6),dp(7));
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,-1,1);
        p.leftMargin=dp(4);p.rightMargin=dp(4);
        row.addView(b,p);
    }
    // ---- A ambient helpers ----
    /** Spec: round icon buttons (40dp circle inside the 48dp touch area) for 뒤로 · 더보기. */
    private void roundHeaderButtons(FrameLayout header){
        boolean dark=AppleStyle.isDark();
        for(int i=0;i<header.getChildCount();i++){
            View child=header.getChildAt(i);
            if(!(child instanceof ImageButton))continue;
            GradientDrawable circle=new GradientDrawable();
            circle.setShape(GradientDrawable.OVAL);
            circle.setColor(dark?0x1fffffff:0xffffffff);
            if(!dark)circle.setStroke(Math.max(1,dp(1)),AppleStyle.CARD_BORDER);
            android.graphics.drawable.Drawable face=new android.graphics.drawable.InsetDrawable(circle,dp(4));
            child.setBackground(new android.graphics.drawable.RippleDrawable(
                android.content.res.ColorStateList.valueOf(dark?0x33ffffff:0x241c1917),face,circle));
        }
    }
    private View captionedCircle(LogosIcons.Icon icon,String caption,String description,View.OnClickListener click){
        LinearLayout item=column();
        item.setGravity(Gravity.CENTER_HORIZONTAL);
        item.setClickable(true);
        item.setFocusable(true);
        item.setContentDescription(description);
        item.setOnClickListener(click);
        item.setMinimumHeight(dp(40));
        AppleStyle.quietAction(item,false);
        int kind=AppleStyle.pastelKind(icon,caption);
        ImageView circle=LogosIcons.image(this,icon,AppleStyle.pastelInk(kind));
        GradientDrawable face=new GradientDrawable();
        face.setShape(GradientDrawable.OVAL);
        face.setColor(AppleStyle.pastelFill(kind));
        circle.setBackground(face);
        item.addView(circle,new LinearLayout.LayoutParams(dp(56),dp(56)));
        TextView label=text(caption,13,AppleStyle.ink2(),true);
        label.setGravity(Gravity.CENTER);
        label.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        label.setPadding(0,dp(6),0,0);
        item.addView(label,new LinearLayout.LayoutParams(-2,-2));
        AppleStyle.pressScale(item);
        return item;
    }
    private Button ambientPill(String label,LogosIcons.Icon icon){
        Button b=button(label);
        b.setGravity(Gravity.CENTER);
        b.setTextSize(15);
        b.setTypeface(AppleStyle.font(this,true));
        AppleStyle.pill(b,AppleStyle.subtleFill(),AppleStyle.INK);
        LogosIcons.start(b,icon);
        return b;
    }
    private LinearLayout.LayoutParams barButton(float weight){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,-1,weight);
        p.leftMargin=dp(4);p.rightMargin=dp(4);
        return p;
    }
    private LinearLayout chip(String label,int dotColor,boolean breathing){
        LinearLayout chip=row();
        chip.setPadding(dp(10),dp(4),dp(12),dp(4));
        chip.setBackground(AppleStyle.rounded(this,0x991c1917,999));
        if(dotColor!=0){
            View dot=breathing?new AmbientViews.BreathingDot(this,dotColor):new View(this);
            if(!breathing){
                GradientDrawable d=new GradientDrawable();d.setShape(GradientDrawable.OVAL);d.setColor(dotColor);
                dot.setBackground(d);
            }
            LinearLayout.LayoutParams ds=new LinearLayout.LayoutParams(dp(breathing?14:8),dp(breathing?14:8));
            ds.rightMargin=dp(6);
            chip.addView(dot,ds);
        }
        TextView t=text(label,13,Color.WHITE,true);
        t.setTag("chip_text");
        chip.addView(t);
        return chip;
    }
    /** Chips over the video (live, recording time, ended). Not clickable: touches reach the video. */
    private void buildVideoBadges(){
        videoBadges=new FrameLayout(this);
        videoBadges.setClickable(false);
        liveChip=chip("라이브",0xffff5a75,true);
        liveChip.setContentDescription("라이브 방송 중");
        FrameLayout.LayoutParams tl=new FrameLayout.LayoutParams(-2,-2,Gravity.TOP|Gravity.START);
        tl.setMargins(dp(12),dp(12),dp(12),dp(12));
        videoBadges.addView(liveChip,tl);
        recChip=chip("00:00:00",0xffff5a75,false);
        recChipText=(TextView)recChip.findViewWithTag("chip_text");
        recChipText.setTypeface(Typeface.MONOSPACE,Typeface.BOLD);
        recChip.setVisibility(View.GONE);
        FrameLayout.LayoutParams tr=new FrameLayout.LayoutParams(-2,-2,Gravity.TOP|Gravity.END);
        tr.setMargins(dp(12),dp(12),dp(12),dp(12));
        videoBadges.addView(recChip,tr);
        endedChip=chip("영상이 끝났어요",0,false);
        ImageView check=LogosIcons.image(this,LogosIcons.Icon.CHECK,Color.WHITE);
        LinearLayout.LayoutParams cp=new LinearLayout.LayoutParams(dp(18),dp(18));
        cp.rightMargin=dp(6);
        endedChip.addView(check,0,cp);
        endedChip.setVisibility(View.GONE);
        videoBadges.addView(endedChip,new FrameLayout.LayoutParams(-2,-2,Gravity.CENTER));
        phoneColumn.addView(videoBadges,new FrameLayout.LayoutParams(-1,dp(220)));
    }
    /** Listening mode: blurred poster + headphones + decorative sound bars in the video slot. */
    private void buildListenArt(){
        listenArt=new FrameLayout(this);
        listenArt.setBackground(AppleStyle.rounded(this,AppleStyle.CONTROL,20));
        listenArt.setClipToOutline(true);
        listenPoster=new ImageView(this);
        listenPoster.setScaleType(ImageView.ScaleType.CENTER_CROP);
        listenPoster.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        listenArt.addView(listenPoster,new FrameLayout.LayoutParams(-1,-1));
        View shade=new View(this);
        shade.setBackgroundColor(0x591c1917);
        listenArt.addView(shade,new FrameLayout.LayoutParams(-1,-1));
        LinearLayout middle=column();
        middle.setGravity(Gravity.CENTER_HORIZONTAL);
        ImageView phones=LogosIcons.image(this,LogosIcons.Icon.HEADPHONES,Color.WHITE);
        phones.setScaleType(ImageView.ScaleType.FIT_CENTER);
        middle.addView(phones,new LinearLayout.LayoutParams(dp(48),dp(48)));
        listenWave=new AmbientViews.WaveBars(this,0xe6ffffff,28);
        LinearLayout.LayoutParams wave=new LinearLayout.LayoutParams(dp(200),dp(36));
        wave.topMargin=dp(12);
        middle.addView(listenWave,wave);
        listenArt.addView(middle,new FrameLayout.LayoutParams(-2,-2,Gravity.CENTER));
        LinearLayout listenChip=chip("듣기 모드",0,false);
        FrameLayout.LayoutParams tl=new FrameLayout.LayoutParams(-2,-2,Gravity.TOP|Gravity.START);
        tl.setMargins(dp(12),dp(12),dp(12),dp(12));
        listenArt.addView(listenChip,tl);
        listenArt.setContentDescription("듣기 모드: 소리만 재생 중");
        listenArt.setVisibility(View.GONE);
        LinearLayout.LayoutParams size=new LinearLayout.LayoutParams(-1,
            Math.max(dp(160),(getResources().getDisplayMetrics().widthPixels-dp(32))*9/16));
        size.topMargin=dp(4);
        root.addView(listenArt,size);
    }
    private void syncOverlays(){
        boolean expanded=fullscreen!=null&&fullscreen.isActive();
        if(videoBadges!=null){
            boolean show=!inPip&&!audioOnly&&!expanded&&videoFrame!=null&&videoFrame.getVisibility()==View.VISIBLE;
            videoBadges.setVisibility(show?View.VISIBLE:View.GONE);
            liveChip.setVisibility(live?View.VISIBLE:View.GONE);
            boolean showEnded=!live&&ended;
            endedChip.setVisibility(showEnded?View.VISIBLE:View.GONE);
            videoBadges.setBackgroundColor(showEnded?0x66000000:Color.TRANSPARENT);
        }
        if(bottomBar!=null&&expanded)bottomBar.setVisibility(View.GONE);
        // Landscape letterbox (16:9 video on a wider screen) stays black instead of the gray page canvas.
        if(ambientArt!=null&&ambientShade!=null){
            if(expanded||inPip){
                ambientArt.setVisibility(View.GONE);
                ambientShade.setVisibility(View.GONE);
            }else if(ambientShade.getVisibility()!=View.VISIBLE){
                ambientShade.setVisibility(View.VISIBLE);
                refreshAmbient();
            }
        }
    }
    /** Ambient backdrop: video frame → thumbnail → fixed sunrise colors (spec 7.1 fallbacks). */
    private void refreshAmbient(){
        if(ambientArt==null)return;
        Bitmap frameShot=MiniPlaybackThumbnail.get(uri);
        if(frameShot!=null){applyAmbient(frameShot);return;}
        applyAmbient(null);
        String art=downloadThumbnail;
        if(art==null||art.isEmpty())return;
        String forUri=uri;
        PlayerArtwork.load(art,dp(320),bitmap->{
            if(isFinishing()||!forUri.equals(uri))return;
            if(bitmap!=null)applyAmbient(bitmap);
        });
    }
    private void applyAmbient(Bitmap art){
        boolean dark=AppleStyle.isDark();
        int tint=art==null?PlayerArtwork.FALLBACK_TOP:PlayerArtwork.representative(art);
        int canvas=AppleStyle.CANVAS;
        int second=art==null?PlayerArtwork.FALLBACK_BOTTOM:PlayerArtwork.secondary(art,tint);
        int top=PlayerArtwork.blend(tint,canvas,dark?.35f:.5f);
        int middle=PlayerArtwork.blend(second,canvas,dark?.6f:.72f);
        if(art==null){
            ambientArt.setImageDrawable(null);
            ambientArt.setVisibility(View.GONE);
        }else{
            ambientArt.setVisibility(View.VISIBLE);
            if(AppleStyle.canBlur()){
                ambientArt.setImageBitmap(art);
                ambientArt.setRenderEffect(android.graphics.RenderEffect.createBlurEffect(
                    dp(34),dp(34),android.graphics.Shader.TileMode.CLAMP));
            }else ambientArt.setImageBitmap(PlayerArtwork.soften(art));
            ambientArt.setAlpha(dark?.5f:.34f);
            top=(top&0x00ffffff)|0x99000000;
        }
        GradientDrawable shade=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
            new int[]{top,middle,canvas});
        ambientShade.setBackground(shade);
    }
    private void buildNextCard(){
        nextCard=column();
        nextCard.setPadding(dp(12),dp(12),dp(12),dp(12));
        nextCard.setBackground(AppleStyle.glass(this,AppleStyle.CARD));
        nextCard.setClickable(true);
        nextCard.setFocusable(true);
        nextCard.setOnClickListener(v->openNextNow());
        LinearLayout top=row();
        nextTile=new FrameLayout(this);
        nextTile.setBackground(AppleStyle.rounded(this,PlayerArtwork.FALLBACK_TOP,12));
        nextTile.setClipToOutline(true);
        nextThumb=new ImageView(this);
        nextThumb.setScaleType(ImageView.ScaleType.CENTER_CROP);
        nextThumb.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        nextTile.addView(nextThumb,new FrameLayout.LayoutParams(-1,-1));
        LinearLayout audioTile=row();
        audioTile.setGravity(Gravity.CENTER);
        audioTile.setBackground(AppleStyle.rounded(this,AppleStyle.SOFT_RED,12));
        audioTile.addView(LogosIcons.image(this,LogosIcons.Icon.HEADPHONES,AppleStyle.ACCENT),
            new LinearLayout.LayoutParams(dp(24),dp(24)));
        AmbientViews.WaveBars tileWave=new AmbientViews.WaveBars(this,AppleStyle.ACCENT,6);
        LinearLayout.LayoutParams tw=new LinearLayout.LayoutParams(dp(24),dp(22));
        tw.leftMargin=dp(4);
        audioTile.addView(tileWave,tw);
        audioTile.setVisibility(View.GONE);
        nextAudioTile=audioTile;
        nextTile.addView(audioTile,new FrameLayout.LayoutParams(-1,-1));
        nextRing=new AmbientViews.CountdownRing(this);
        nextRing.setVisibility(View.GONE);
        nextTile.addView(nextRing,new FrameLayout.LayoutParams(dp(40),dp(40),Gravity.CENTER));
        top.addView(nextTile,new LinearLayout.LayoutParams(dp(96),dp(54)));
        LinearLayout words=column();
        words.setPadding(dp(12),0,0,0);
        nextLabel=text("다음 영상",13,AppleStyle.ACCENT,true);
        nextLabel.setCompoundDrawablePadding(dp(4));
        LogosIcons.start(nextLabel,LogosIcons.Icon.SKIP_NEXT);
        words.addView(nextLabel);
        nextTitleText=text("",15,AppleStyle.INK,true);
        nextTitleText.setMaxLines(2);
        nextTitleText.setEllipsize(TextUtils.TruncateAt.END);
        words.addView(nextTitleText);
        top.addView(words,new LinearLayout.LayoutParams(0,-2,1));
        nextCard.addView(top,new LinearLayout.LayoutParams(-1,-2));
        nextCancel=button("취소");
        nextCancel.setGravity(Gravity.CENTER);
        nextCancel.setTextSize(15);
        nextCancel.setTypeface(AppleStyle.font(this,true));
        AppleStyle.pill(nextCancel,AppleStyle.subtleFill(),AppleStyle.INK);
        LogosIcons.start(nextCancel,LogosIcons.Icon.CLOSE);
        nextCancel.setOnClickListener(v->dismissNext());
        nextCancel.setVisibility(View.GONE);
        LinearLayout.LayoutParams cancelSize=new LinearLayout.LayoutParams(-1,dp(48));
        cancelSize.topMargin=dp(12);
        nextCard.addView(nextCancel,cancelSize);
        nextCard.setVisibility(View.GONE);
        addRow(root,nextCard,16);
    }
    /** Card tap: go to the shown next item right away (countdown target first). */
    private void openNextNow(){
        if(audioOnly){
            PlaybackSessionService session=PlaybackSessionService.get();
            Intent target=session!=null&&session.pendingListenNext()!=null?session.pendingListenNext():previewReplay;
            if(session!=null)session.cancelListenAdvance();
            if(target!=null)switchVideo(target,getIntent(),true);
            return;
        }
        Intent target=pendingReplay!=null?pendingReplay:previewReplay;
        if(target==null)return;
        PlaybackSessionService.trace("NEXT_CARD_TAP","countdown="+(pendingReplay!=null));
        switchVideo(target,getIntent());
    }
    private void dismissNext(){
        nextDismissed=true;
        if(audioOnly){
            PlaybackSessionService session=PlaybackSessionService.get();
            if(session!=null)session.cancelListenAdvance();
        }
        cancelAutoplay();
        if(nextCard==null)return;
        if(AppleStyle.animationsOff(this)){refreshNextCard();return;}
        nextCard.animate().alpha(0f).setDuration(160)
            .setInterpolator(new android.view.animation.AccelerateInterpolator())
            .withEndAction(()->{nextCard.setAlpha(1f);refreshNextCard();}).start();
    }
    private void refreshSecondaryRow(){
        if(secondaryRow==null)return;
        boolean show=AppSettings.enabled(this,AppSettings.SHOW_CONTROLS)&&!inPip&&!audioOnly&&!nextCounting;
        secondaryRow.setVisibility(show?View.VISIBLE:View.GONE);
    }
    /** Next card: preview while playing (feature 1), countdown after the end, audio style in listening mode (feature 2). */
    private void refreshNextCard(){
        if(nextCard==null)return;
        PlaybackSessionService session=PlaybackSessionService.get();
        long now=SystemClock.elapsedRealtime();
        long deadline=0;
        Intent target=previewReplay;
        if(audioOnly){
            if(session!=null&&session.pendingListenNext()!=null){
                target=session.pendingListenNext();
                deadline=session.listenAdvanceDeadline();
            }
        }else if(pendingReplay!=null&&autoplay.deadline()>0){
            target=pendingReplay;
            deadline=autoplay.deadline();
        }
        boolean counting=deadline>now;
        boolean show=!live&&target!=null&&!inPip&&(counting||!nextDismissed);
        boolean started=counting&&!nextCounting;
        nextCounting=counting&&show;
        refreshSecondaryRow();
        if(!show){nextCard.setVisibility(View.GONE);nextRing.stop();nextRingDeadline=0;return;}
        String nextTitle=target.getStringExtra("offline_title");
        if(nextTitle==null||nextTitle.trim().isEmpty())nextTitle="다음 영상";
        nextTitle=nextTitle.replace('\n',' ').replace('\r',' ');
        String kind=audioOnly?"다음 듣기":"다음 영상";
        int seconds=counting?(int)((deadline-now+999)/1000):0;
        nextLabel.setText(counting?seconds+"초 뒤 "+kind:kind);
        nextTitleText.setText(wordWrap(nextTitle));
        String message=seconds+"초 뒤 다음 영상이 재생돼요";
        nextCard.setContentDescription((counting?message:kind)+". "+nextTitle+". 눌러서 바로 재생");
        nextCancel.setContentDescription(message+". "+nextTitle+". 자동 재생 취소");
        nextCancel.setVisibility(counting?View.VISIBLE:View.GONE);
        GradientDrawable face=AppleStyle.glass(this,AppleStyle.CARD);
        if(counting)face.setStroke(dp(2),AppleStyle.ACCENT);
        nextCard.setBackground(face);
        nextAudioTile.setVisibility(audioOnly?View.VISIBLE:View.GONE);
        nextThumb.setVisibility(audioOnly?View.GONE:View.VISIBLE);
        if(!audioOnly){
            String thumb=target.getStringExtra("offline_thumbnail");
            if(thumb==null)thumb="";
            if(!thumb.equals(nextThumbUrl)){
                nextThumbUrl=thumb;
                // nexturl-only items carry no thumbnail: default poster (gradient tile with a play mark).
                nextThumb.setImageDrawable(null);
                nextTile.setBackground(posterTile());
                String wanted=thumb;
                if(!thumb.isEmpty())PlayerArtwork.load(thumb,dp(192),bitmap->{
                    if(bitmap!=null&&wanted.equals(nextThumbUrl))nextThumb.setImageBitmap(bitmap);
                });
            }
        }
        if(counting){
            if(deadline!=nextRingDeadline){nextRing.start(deadline,ReplayAutoplay.DELAY_MS);nextRingDeadline=deadline;}
            nextRing.setVisibility(View.VISIBLE);
        }else{nextRing.stop();nextRing.setVisibility(View.GONE);nextRingDeadline=0;}
        boolean wasHidden=nextCard.getVisibility()!=View.VISIBLE;
        nextCard.setVisibility(View.VISIBLE);
        if((started||wasHidden)&&!AppleStyle.animationsOff(this)){
            nextCard.setAlpha(0f);
            nextCard.setTranslationY(dp(16));
            nextCard.animate().alpha(1f).translationY(0f).setDuration(240)
                .setInterpolator(new android.view.animation.DecelerateInterpolator(1.3f)).start();
            if(started&&scroller!=null)scroller.post(()->scroller.smoothScrollTo(0,
                Math.max(0,nextCard.getBottom()-scroller.getHeight()+(bottomBar==null?0:bottomBar.getHeight())+dp(40))));
        }
    }
    private android.graphics.drawable.Drawable posterTile(){
        GradientDrawable g=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
            new int[]{PlayerArtwork.FALLBACK_TOP,PlayerArtwork.FALLBACK_BOTTOM});
        g.setCornerRadius(dp(12));
        android.graphics.drawable.Drawable play=getDrawable(getResources().getIdentifier(
            "logos_ic_play","drawable",getPackageName())).mutate();
        play.setTint(Color.WHITE);
        android.graphics.drawable.LayerDrawable layers=new android.graphics.drawable.LayerDrawable(
            new android.graphics.drawable.Drawable[]{g,play});
        int inset=dp(17);
        layers.setLayerInset(1,dp(38),inset,dp(38),inset);
        return layers;
    }
    private void refreshSourceLine(){
        if(sourceLine==null)return;
        String date=sourceDate==null?"":sourceDate.trim();
        sourceLine.setText(live?"연세중앙교회":date.isEmpty()?"연세중앙교회":"연세중앙교회 · "+date);
    }
    private void addRow(LinearLayout container,LinearLayout child,int top){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);
        container.addView(child,p);
    }
    /** Keep each word on one line: U+2060 WORD JOINER between characters inside a word (API 21+). */
    static String wordWrap(String value){
        if(value==null||value.isEmpty())return "";
        StringBuilder out=new StringBuilder(value.length()*2);
        for(int i=0;i<value.length();i++){
            char c=value.charAt(i);
            if(i>0){
                char prev=value.charAt(i-1);
                if(!Character.isWhitespace(prev)&&!Character.isWhitespace(c)&&prev!='⁠'&&c!='⁠')out.append('⁠');
            }
            out.append(c);
        }
        return out.toString();
    }

    private void build(){
        FrameLayout frame=new FrameLayout(this);
        displayRoot=frame;
        frame.setBackgroundColor(AppleStyle.CANVAS);
        setContentView(frame);
        // A ambient backdrop: blurred art (Android 12+) or a softened copy, under a canvas gradient.
        ambientArt=new ImageView(this);
        ambientArt.setScaleType(ImageView.ScaleType.CENTER_CROP);
        ambientArt.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        frame.addView(ambientArt,new FrameLayout.LayoutParams(-1,dp(520)));
        ambientShade=new View(this);
        ambientShade.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        frame.addView(ambientShade,new FrameLayout.LayoutParams(-1,-1));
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
        FrameLayout bar=AppleStyle.transparentHeader(this,live?"라이브 방송":"영상 재생",menu,()->returnToCatalog("‹ button"));
        topBar=bar;
        for(int i=0;i<bar.getChildCount();i++){
            View child=bar.getChildAt(i);
            if(child instanceof TextView){playerHeading=(TextView)child;break;}
        }
        roundHeaderButtons(bar);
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
        buildVideoBadges();
        area.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,oright,obottom)->positionVideo());
        if(Build.VERSION.SDK_INT>=23)sc.setOnScrollChangeListener((v,x,y,oldX,oldY)->positionVideo());
        root.addView(area,videoLayout());
        buildListenArt();
        sourceLine=text("",13,AppleStyle.ink2(),true);
        sourceLine.setPadding(0,dp(16),0,0);
        root.addView(sourceLine,new LinearLayout.LayoutParams(-1,-2));
        refreshSourceLine();
        playbackTitle=text(wordWrap(title),24,AppleStyle.INK,true);
        playbackTitle.setPadding(0,dp(2),0,0);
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

        // A ambient: big transport, secondary actions, next card, download card, sticky glass record bar.
        transportRow=row();
        transportRow.setGravity(Gravity.CENTER);
        rewindButton=AppleStyle.circleIcon(this,LogosIcons.Icon.UNDO,"10초 뒤로",AppleStyle.subtleFill(),AppleStyle.INK);
        rewindButton.setOnClickListener(v->skipBy(-10000));
        forwardButton=AppleStyle.circleIcon(this,LogosIcons.Icon.REDO,"10초 앞으로",AppleStyle.subtleFill(),AppleStyle.INK);
        forwardButton.setOnClickListener(v->skipBy(10000));
        boolean dark=AppleStyle.isDark();
        ImageButton toggle=AppleStyle.circleIcon(this,LogosIcons.Icon.PLAY,"재생",
            AppleStyle.primaryFill(),Color.WHITE);
        toggle.setTag(null);
        LogosIcons.show(toggle,LogosIcons.Icon.PLAY);
        toggle.setScaleType(ImageView.ScaleType.FIT_CENTER);
        toggle.setPadding(dp(30),dp(30),dp(30),dp(30));
        toggle.setElevation(dp(6));
        playbackToggle=toggle;
        toggle.setEnabled(false);
        toggle.setOnClickListener(v->togglePlayback());
        LinearLayout.LayoutParams sideSize=new LinearLayout.LayoutParams(dp(56),dp(56));
        sideSize.setMargins(dp(20),0,dp(20),0);
        transportRow.addView(rewindButton,sideSize);
        transportRow.addView(toggle,new LinearLayout.LayoutParams(dp(88),dp(88)));
        transportRow.addView(forwardButton,new LinearLayout.LayoutParams(sideSize));
        if(live){rewindButton.setVisibility(View.GONE);forwardButton.setVisibility(View.GONE);}
        addRow(root,transportRow,12);

        secondaryRow=row();
        playbackActions=secondaryRow;
        if(live){
            // Live: three round buttons with a 13sp caption (작은 화면 · 듣기 · 전체화면).
            secondaryRow.setGravity(Gravity.CENTER);
            if(AppSettings.enabled(this,AppSettings.PIP_BUTTON)){
                pagePipButton=captionedCircle(LogosIcons.Icon.PIP,"작은 화면","작은 화면으로 보기",v->enterPip());
                secondaryRow.addView(pagePipButton,new LinearLayout.LayoutParams(0,-2,1));
            }
            audioOnlyButton=captionedCircle(LogosIcons.Icon.HEADPHONES,"듣기","듣기 모드로 전환",v->toggleAudio());
            secondaryRow.addView(audioOnlyButton,new LinearLayout.LayoutParams(0,-2,1));
            displayModeButton=captionedCircle(LogosIcons.Icon.FULLSCREEN,"전체화면","전체화면으로 보기",v->enterFullscreen());
            secondaryRow.addView(displayModeButton,new LinearLayout.LayoutParams(0,-2,1));
        }else{
            Button listen=ambientPill("듣기 모드",LogosIcons.Icon.HEADPHONES);
            listen.setContentDescription("듣기 모드로 전환");
            listen.setOnClickListener(v->toggleAudio());
            audioOnlyButton=listen;
            addSpacedButton(secondaryRow,listen);
            Button full=ambientPill("전체화면",LogosIcons.Icon.FULLSCREEN);
            full.setContentDescription("전체화면으로 보기");
            full.setOnClickListener(v->enterFullscreen());
            displayModeButton=full;
            addSpacedButton(secondaryRow,full);
        }
        addRow(root,secondaryRow,16);
        watchVideoButton=ambientPill("영상 보기",LogosIcons.Icon.PLAY);
        watchVideoButton.setContentDescription("영상 보기");
        watchVideoButton.setPadding(dp(20),0,dp(20),0);
        watchVideoButton.setOnClickListener(v->toggleAudio());
        watchVideoButton.setVisibility(View.GONE);
        LinearLayout.LayoutParams watchSize=new LinearLayout.LayoutParams(-2,dp(48));
        watchSize.gravity=Gravity.CENTER_HORIZONTAL;
        watchSize.topMargin=dp(16);
        root.addView(watchVideoButton,watchSize);

        buildNextCard();
        previewReplay=live?null:nextReplay();

        if(!live&&(uri.startsWith("https://")||uri.startsWith("http://"))){
            LinearLayout downloadCard=column();
            downloadCard.setPadding(dp(12),dp(12),dp(12),dp(12));
            downloadCard.setBackground(AppleStyle.cardBackground(this));
            AppleStyle.styleCardElevation(downloadCard);
            downloadActions=downloadCard;
            TextView downloadTitle=AppleStyle.label(this,"영상 받기",13,AppleStyle.ink2(),true);
            downloadTitle.setPadding(dp(4),0,0,dp(4));
            downloadCard.addView(downloadTitle);
            addDownloadButton(downloadCard,false);
            addDownloadButton(downloadCard,true);
            addRow(root,downloadCard,16);
        }

        // Sticky glass bar: 녹화(red, widest) · 녹음 · 길이. The only length control (portrait page).
        LinearLayout glassBar=column();
        bottomBar=glassBar;
        recorderActions=glassBar;
        glassBar.setPadding(dp(8),dp(8),dp(8),dp(8));
        glassBar.setBackground(AppleStyle.glass(this,AppleStyle.CARD));
        glassBar.setClickable(true);
        android.animation.LayoutTransition expand=new android.animation.LayoutTransition();
        expand.enableTransitionType(android.animation.LayoutTransition.CHANGING);
        expand.setDuration(AppleStyle.animationsOff(this)?0:280);
        expand.setInterpolator(android.animation.LayoutTransition.CHANGING,
            new android.view.animation.PathInterpolator(.4f,0f,.2f,1f));
        glassBar.setLayoutTransition(expand);
        recordHeader=row();
        recordHeader.setPadding(dp(8),dp(8),dp(8),dp(4));
        recordRing=new AmbientViews.ProgressRing(this);
        recordHeader.addView(recordRing,new LinearLayout.LayoutParams(dp(44),dp(44)));
        recordTimer=text("00:00:00",30,AppleStyle.INK,true);
        recordTimer.setPadding(dp(12),0,0,0);
        recordTimer.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_NONE);
        recordHeader.addView(recordTimer,new LinearLayout.LayoutParams(0,-2,1));
        recordHeader.setVisibility(View.GONE);
        glassBar.addView(recordHeader,new LinearLayout.LayoutParams(-1,-2));
        recordingStatus=text("",13,AppleStyle.ink2(),false);
        recordingStatus.setPadding(dp(8),0,dp(8),dp(6));
        recordingStatus.setVisibility(View.GONE);
        glassBar.addView(recordingStatus,new LinearLayout.LayoutParams(-1,-2));
        LinearLayout barRow=row();
        recordAction=button("녹화");
        recordAction.setGravity(Gravity.CENTER);
        recordAction.setTextSize(15);
        recordAction.setTypeface(AppleStyle.font(this,true));
        AppleStyle.recordPill(recordAction);
        recordAction.setOnClickListener(v->{
            if(RecordingService.activeNow)showRecordMenu();else toggleRecord(false);
        });
        barRow.addView(recordAction,barButton(1.4f));
        recordAudio=ambientPill("녹음",LogosIcons.Icon.MIC);
        recordAudio.setContentDescription("음성 녹음");
        recordAudio.setOnClickListener(v->toggleRecord(true));
        barRow.addView(recordAudio,barButton(1f));
        recordDiscard=button("취소");
        recordDiscard.setContentDescription(RecordingDiscardActivity.LABEL);
        recordDiscard.setGravity(Gravity.CENTER);
        recordDiscard.setTextSize(15);
        recordDiscard.setTypeface(AppleStyle.font(this,true));
        GradientDrawable outline=AppleStyle.rounded(this,Color.TRANSPARENT,999);
        outline.setStroke(dp(1.5f),AppleStyle.CONTROL_BORDER);
        recordDiscard.setBackground(AppleStyle.pressable(this,outline));
        recordDiscard.setTextColor(AppleStyle.INK);
        LogosIcons.start(recordDiscard,LogosIcons.Icon.CLOSE);
        recordDiscard.setVisibility(View.GONE);
        recordDiscard.setOnClickListener(v->RecordingDiscardActivity.confirm(this,RecordingService.captureToken()));
        barRow.addView(recordDiscard,barButton(1f));
        audioLength=RecordingDurationDialog.lengthButton(this);
        audioLength.setGravity(Gravity.CENTER);
        audioLength.setTextSize(15);
        audioLength.setTypeface(AppleStyle.font(this,true));
        AppleStyle.pill(audioLength,AppleStyle.subtleFill(),AppleStyle.INK);
        LogosIcons.start(audioLength,LogosIcons.Icon.CLOCK);
        barRow.addView(audioLength,barButton(1f));
        glassBar.addView(barRow,new LinearLayout.LayoutParams(-1,dp(56)));
        FrameLayout.LayoutParams barSlot=new FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM);
        barSlot.setMargins(dp(16),0,dp(16),dp(12));
        phoneColumn.addView(glassBar,barSlot);
        glassBar.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or2,ob)->{
            int room=(v.getVisibility()==View.VISIBLE?b-t:0)+dp(28);
            if(root.getPaddingBottom()!=room)root.setPadding(root.getPaddingLeft(),root.getPaddingTop(),root.getPaddingRight(),room);
        });
        refreshRecordButtons();
        refreshNextCard();
        if(!live)listenTimeline.setVisibility(View.VISIBLE);
        if(audioOnly)applyListeningMode();
        refreshAmbient();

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
            public void restoreVideoPosition(){
                if(videoFrame!=null)videoFrame.post(()->positionVideo());
                syncOptionalControls();
            }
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
        center.setBackground(AppleStyle.rounded(this,0xb81c1917,AppleStyle.CARD));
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
        chromeTimeline.setBackground(AppleStyle.rounded(this,0xd41c1917,18));
        chromePosition=chromeTime("00:00");
        chromeDuration=chromeTime("00:00");
        chromeSeek=new SeekBar(this);
        chromeSeek.setContentDescription("영상 재생 위치");
        chromeSeek.setProgressTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
        chromeSeek.setThumbTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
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
        View host=phoneColumn!=null?phoneColumn:displayRoot;
        host.getLocationInWindow(framePos);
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
        if(videoBadges!=null){
            FrameLayout.LayoutParams badges=new FrameLayout.LayoutParams(lp.width,lp.height);
            badges.leftMargin=lp.leftMargin;
            badges.topMargin=lp.topMargin;
            videoBadges.setLayoutParams(badges);
        }
    }

    private void startVideo(){
        prepared=false;
        refreshPlaybackButton();
        if(!PlaybackSource.supported(uri)){
            showProblem(MobileHomeActivity.hasTvEngine()?"이 화면에서 영상을 열 수 없어요. 재생 옵션에서 기존 TV 화면으로 열어 보세요.":"이 영상을 열 수 없어요. 방송 상태를 확인해 주세요.");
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
                ended=false;
                refreshPlaybackButton();
                syncOverlays();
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
                if(!live){ended=true;syncOverlays();beginAutoplay(mp);}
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

    private Intent nextReplay(){return nextReplayFor(this,getIntent(),uri);}
    /** Next replay after current (same rules as the 10s autoplay). PlaybackSessionService uses it in listening mode. */
    static Intent nextReplayFor(android.content.Context context,Intent current,String uri){
        if(current==null||uri==null)return null;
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
            return MobileHomeActivity.videoIntent(context,MobilePlayerActivity.class,item,
                current.getStringExtra("play_key"),group,index);
        }catch(Exception error){
            AppLog.w("LogosboxPlayer","Cannot open next replay",error);
            return null;
        }
    }

    /** {url,title,resumeKey} of a replay Intent from MobileHomeActivity.videoIntent; null when unplayable. */
    static String[] replaySource(Intent i){
        String url="",title=i.getStringExtra("offline_title");
        try{
            Object item=i.getSerializableExtra("Video");
            if(item!=null){
                Object result=item.getClass().getMethod("getUrl").invoke(item);
                if(result!=null)url=String.valueOf(result);
                if(title==null||title.trim().isEmpty()){
                    Object text=item.getClass().getMethod("getTitle").invoke(item);
                    if(text!=null)title=String.valueOf(text);
                }
            }
        }catch(Exception ignored){}
        if(url.isEmpty()){String banner=i.getStringExtra("bannerUrl");if(banner!=null)url=banner;}
        if(!PlaybackSource.supported(url))return null;
        String date=i.getStringExtra("session_date");
        String key=SermonPlaybackResume.key(i.getStringExtra("offline_id"),i.getStringExtra("offline_alt"),url,date==null?"":date);
        if(key==null||key.isEmpty()){
            String extra=i.getStringExtra(PlaybackSessionService.EXTRA_RESUME_KEY);
            key=extra==null?"":extra;
        }
        return new String[]{url,title==null||title.trim().isEmpty()?"다음 영상":title,key};
    }
    /** PlaybackSessionService moved to the next item in listening mode; follow it if this screen is open. */
    static void listeningAdvanced(Intent next){
        MobilePlayerActivity player=currentPlayer.get();
        if(player!=null)player.runOnUiThread(()->{
            if(!player.isFinishing()&&player.audioOnly)player.switchVideo(next,player.getIntent(),true);
        });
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
        // The card below the video carries the countdown; fullscreen keeps a centered glass card.
        boolean overlay=fullscreen!=null&&fullscreen.isActive();
        refreshNextCard();
        if(!overlay){
            if(cancelReplay!=null)cancelReplay.setVisibility(View.GONE);
            handler.postDelayed(autoplayTick,1000);
            return;
        }
        if(cancelReplay==null){
            cancelReplay=AppleStyle.button(this,"취소",true);
            cancelReplay.setBackground(AppleStyle.pressable(this,AppleStyle.rounded(this,0xd41c1917,999)));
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
        if(nextTitle==null||nextTitle.trim().isEmpty())nextTitle="다음 영상";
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
        refreshNextCard();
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
        if(voice && !live && !MobileHomeActivity.hasTvEngine()){
            toast("라이브 방송에서만 녹음할 수 있어요");return false;
        }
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
        if(playbackToggle!=null)playbackToggle.setVisibility(View.VISIBLE);
        if(rewindButton!=null){
            int seek=live?View.GONE:View.VISIBLE;
            rewindButton.setVisibility(seek);
            forwardButton.setVisibility(seek);
        }
        playerHeading.setText(audioOnly?"듣기 모드":live?"라이브 방송":"영상 재생");
        if(watchVideoButton!=null)watchVideoButton.setVisibility(audioOnly?View.VISIBLE:View.GONE);
        if(pagePipButton!=null)pagePipButton.setVisibility(live&&!audioOnly?View.VISIBLE:View.GONE);
        videoFrame.setVisibility(audioOnly?View.GONE:View.VISIBLE);
        if(listenArt!=null){
            listenArt.setVisibility(audioOnly?View.VISIBLE:View.GONE);
            if(audioOnly)refreshListenPoster();
        }
        listenTimeline.setVisibility(!live?View.VISIBLE:View.GONE);
        syncOptionalControls();
        if(video!=null){
            video.setKeepScreenOn(!audioOnly);
            video.setVisibility(audioOnly?View.INVISIBLE:View.VISIBLE);
            PlaybackSessionService playback=PlaybackSessionService.get();
            if(playback!=null){
                playback.setListeningMode(audioOnly);
                // Listening mode continues with the next item from the service (feature 2).
                playback.setListenQueue(audioOnly&&!live?getIntent():null);
                if(audioOnly)playback.attach(null);
                else if(video.hasSurface())playback.attach(video.getHolder());
            }
        }
        if(prepared)clearProblem();
        refreshPlaybackButton();
        refreshPipParams();
        refreshPreviousReplay();
        refreshNextCard();
        syncOverlays();
    }
    private void refreshListenPoster(){
        if(listenPoster==null)return;
        GradientDrawable fallback=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
            new int[]{PlayerArtwork.FALLBACK_TOP,PlayerArtwork.FALLBACK_BOTTOM});
        fallback.setCornerRadius(dp(AppleStyle.CARD));
        listenArt.setBackground(fallback);
        listenPoster.setImageDrawable(null);
        Bitmap shot=MiniPlaybackThumbnail.get(uri);
        if(shot!=null){setListenPoster(shot);return;}
        if(downloadThumbnail==null||downloadThumbnail.isEmpty())return;
        String forUri=uri;
        PlayerArtwork.load(downloadThumbnail,dp(320),bitmap->{
            if(bitmap!=null&&forUri.equals(uri)&&!isFinishing())setListenPoster(bitmap);
        });
    }
    private void setListenPoster(Bitmap bitmap){
        if(AppleStyle.canBlur()){
            listenPoster.setImageBitmap(bitmap);
            listenPoster.setRenderEffect(android.graphics.RenderEffect.createBlurEffect(
                dp(16),dp(16),android.graphics.Shader.TileMode.CLAMP));
        }else listenPoster.setImageBitmap(PlayerArtwork.soften(bitmap));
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
            AppleStyle.dialogBuilder(this,RecordingService.recordingAudioNow?"음성 녹음 상태":"영상 녹화 상태")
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
        AppleStyle.dialogBuilder(this,live?"라이브 녹화":"영상 녹화·녹음")
            .setItems(choices,(dialog,which)->{
                if(which==0&&videoAllowed)toggleRecord(false);
                else if(which==1&&audioAllowed)toggleRecord(true);
                else toast("설정에서 해당 녹화 기능을 켜 주세요");
            })
            .setNegativeButton("취소",null).show();
    }
    private void showPlayerMenu(){
        final boolean tvAvailable=MobileHomeActivity.hasTvEngine();
        String[] items=live?new String[]{"화면 회전","기존 TV 화면으로 열기","재생 설정","재생 종료"}:
            new String[]{"화면 회전","10초 뒤로","기존 TV 화면으로 열기","재생 설정","재생 종료"};
        if(!tvAvailable)items=live?new String[]{"화면 회전","재생 설정","재생 종료"}:
            new String[]{"화면 회전","10초 뒤로","재생 설정","재생 종료"};
        AppleStyle.dialogBuilder(this,"재생 옵션")
            .setItems(items,(dialog,which)->{
                if(live&&which>0)which++;
                if(!tvAvailable&&which>=2)which++;
                if(which==0)AppSettings.switchOrientation(this);
                else if(which==1){
                    if(video!=null)video.seekTo(Math.max(0,video.getCurrentPosition()-10000));
                }else if(which==2)openOriginalPlayer();
                else if(which==3)navigateTo(new Intent(this,SettingsActivity.class));
                else if(which==4)AppleStyle.dialogBuilder(this,"재생을 종료할까요?")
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
        syncOptionalControls();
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

    private void switchVideo(Intent intent,Intent previous){switchVideo(intent,previous,false);}
    private void switchVideo(Intent intent,Intent previous,boolean keepListening){
        cancelAutoplay();
        String was=uri;
        setIntent(intent);
        identifyVideo();
        if(!uri.equals(was)){
            previousReplay=previous;
            nextReplayStarted=false;
            userStopped=false;
            userPaused=false;
            if(!keepListening)audioOnly=false;
            ended=false;
            nextDismissed=false;
            nextThumbUrl=null;
            previewReplay=live?null:nextReplay();
            applyListeningMode();
            if(playbackTitle!=null)playbackTitle.setText(wordWrap(title));
            refreshSourceLine();
            refreshAmbient();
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
        refreshNextCard();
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
        refreshSecondaryRow();
        if(recorderActions!=null)recorderActions.setVisibility(display);
        if(audioLength!=null)RecordingDurationDialog.updateLengthButton(audioLength);
        if(downloadActions!=null)downloadActions.setVisibility(inPip?View.GONE:View.VISIBLE);
        if(originalFallback!=null)originalFallback.setVisibility(display);
        // The video itself and the settings button remain reachable.
        if(audioOnlyButton!=null && show){
            audioOnlyButton.setEnabled(AppSettings.enabled(this,AppSettings.BACKGROUND_AUDIO));
        }
        syncOverlays();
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
        handler.removeCallbacks(recorderUi);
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
