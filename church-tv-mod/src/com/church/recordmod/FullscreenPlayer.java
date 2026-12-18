package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.pm.ActivityInfo;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.GestureDetector;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityManager;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.MediaController;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;

import java.util.Locale;

/** One fullscreen interface for the service and saved-file players. */
final class FullscreenPlayer {
    interface OrientationOwner { boolean isFullscreenPlayerActive(); }
    interface Host {
        MediaController.MediaPlayerControl player();
        MediaPlayer mediaPlayer();
        default int videoWidth(){MediaPlayer m=mediaPlayer();return m==null?0:m.getVideoWidth();}
        default int videoHeight(){MediaPlayer m=mediaPlayer();return m==null?0:m.getVideoHeight();}
        /** Speed menu support; the session (Media3) host overrides these. */
        default boolean supportsSpeed(){return mediaPlayer()!=null;}
        default float currentSpeed(){
            MediaPlayer m=mediaPlayer();
            if(m==null||Build.VERSION.SDK_INT<23)return 1f;
            try{return m.getPlaybackParams().getSpeed();}catch(Exception e){return 1f;}
        }
        default boolean setPlaybackSpeed(float speed){
            if(Build.VERSION.SDK_INT<23)return false;
            MediaPlayer media=mediaPlayer();if(media==null || !media.isPlaying())return false;
            media.setPlaybackParams(media.getPlaybackParams().setSpeed(speed));return true;
        }
        boolean isLive();
        String title();
        void togglePlayback();
        void openPip();
        void toggleListening();
        void recordVideo();
        void recordAudio();
        void moreOptions();
        boolean hasRecordingActions();
        void restoreVideoPosition();
    }

    private static final String PREFS="logos_fullscreen_player";
    static void resetPreferences(Context context){context.getSharedPreferences(PREFS,0).edit().clear().apply();}
    static boolean gesturesEnabled(Context context){return context.getSharedPreferences(PREFS,0).getBoolean("gestures",true);}
    private final Activity activity;
    private final FrameLayout root;
    private final PlaybackDragMotion sizeMotion;
    private final View normalUi,video;
    private final Host host;
    private final Handler handler=new Handler(Looper.getMainLooper());
    private final AudioManager audio;
    private final FrameLayout layer;
    private final View gestureArea;
    private LinearLayout top,bottom,center;
    private ImageButton rewind,forward,play;
    private Button unlock,recordVideo,recordAudio,recordDiscard;
    private TextView title,time,label,feedback;
    private SeekBar seek;
    private boolean active,pip,locked,visible=true,crop,draggingSeek;
    private boolean gesturesEnabled;
    private int priorOrientation,priorFlags,priorBarsBehavior;
    private float priorBrightness;
    private float selectedSpeed=1f,temporaryOldSpeed=1f;
    private boolean temporarySpeed;
    private int lastVideoWidth=-1,lastVideoHeight=-1;
    private final Runnable hide=()->showControls(false);
    private final Runnable clearFeedback=()->feedback.setVisibility(View.GONE);
    private final Runnable refresh=new Runnable(){
        @Override public void run(){
            if(!active)return;
            updateControls();
            handler.postDelayed(this,650);
        }
    };

    FullscreenPlayer(Activity activity,FrameLayout root,View normalUi,View video,Host host){
        this.activity=activity;this.root=root;this.normalUi=normalUi;this.video=video;this.host=host;
        sizeMotion=new PlaybackDragMotion(root);
        audio=(AudioManager)activity.getSystemService(Context.AUDIO_SERVICE);
        gesturesEnabled=gesturesEnabled(activity);
        layer=new FrameLayout(activity);
        layer.setVisibility(View.GONE);
        gestureArea=new View(activity);
        gestureArea.setContentDescription("영상 화면: 한 번 눌러 재생 조작 표시");
        gestureArea.setFocusable(true);
        layer.addView(gestureArea,new FrameLayout.LayoutParams(-1,-1));
        buildControls();
        root.addView(layer,new FrameLayout.LayoutParams(-1,-1));
        root.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,orr,ob)->{
            if(active&&!pip && (r-l!=orr-ol || b-t!=ob-ot))layoutVideo();
        });
        setupGestures();
    }
    boolean isActive(){return active;}
    PlaybackDragMotion sizeMotion(){return sizeMotion;}
    private int dp(float n){return (int)(activity.getResources().getDisplayMetrics().density*n+.5f);}
    private GradientDrawable background(int color,int radius){
        GradientDrawable d=new GradientDrawable();d.setColor(color);d.setCornerRadius(dp(radius));return d;
    }
    private Button button(String text,String description){
        Button b=new Button(activity);b.setText(text);b.setAllCaps(false);b.setTextSize(14);
        b.setTextColor(Color.WHITE);b.setTypeface(AppleStyle.font(activity,false));
        b.setMinWidth(0);b.setMinimumWidth(0);
        b.setMinHeight(dp(40));b.setMinimumHeight(dp(40));
        b.setPadding(dp(7),0,dp(7),0);
        // No setSingleLine here: it makes the layout very wide and LogosIcons.CenteredIcon then pushes the icon outside the button.
        b.setMaxLines(1);
        b.setEllipsize(android.text.TextUtils.TruncateAt.END);
        b.setBackground(controlBackground());
        b.setContentDescription(description);return b;
    }
    private android.graphics.drawable.Drawable controlBackground(){
        return new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x40ffffff), background(0x1affffff,16), null);
    }
    private ImageButton plainIcon(LogosIcons.Icon icon,String description){
        ImageButton b=LogosIcons.button(activity,icon,description);
        b.setImageTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
        b.setBackgroundColor(Color.TRANSPARENT);
        return b;
    }
    private ImageButton iconButton(LogosIcons.Icon icon,String description){
        ImageButton b=LogosIcons.button(activity,icon,description);
        b.setImageTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
        b.setBackground(controlBackground());
        return b;
    }
    private TextView text(String s,int size){
        TextView t=new TextView(activity);t.setText(s);t.setTextColor(Color.WHITE);
        t.setTypeface(AppleStyle.font(activity,false));
        t.setTextSize(size);t.setGravity(Gravity.CENTER_VERTICAL);return t;
    }
    private LinearLayout row(){
        LinearLayout r=new LinearLayout(activity);r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);return r;
    }
    private void addButton(LinearLayout row,View b,int width){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(width<0?0:dp(width),dp(48),width<0?1:0);
        p.leftMargin=dp(3);p.rightMargin=dp(3);row.addView(b,p);
    }
    private void buildControls(){
        top=row();top.setPadding(dp(4),dp(2),dp(4),dp(2));
        top.setBackground(background(0x991c1917,24));
        ImageButton close=plainIcon(LogosIcons.Icon.BACK, "전체화면 나가기");
        close.setOnClickListener(v->exit());addButton(top,close,48);
        if(host.isLive()){
            // A ambient: live chip (breathing dot + text, not color alone).
            LinearLayout chip=row();
            chip.setPadding(dp(10),dp(4),dp(12),dp(4));
            chip.setBackground(background(0x33ffffff,999));
            chip.setContentDescription("라이브 방송 중");
            AmbientViews.BreathingDot dot=new AmbientViews.BreathingDot(activity,0xffff5a75);
            LinearLayout.LayoutParams ds=new LinearLayout.LayoutParams(dp(14),dp(14));
            ds.rightMargin=dp(6);
            chip.addView(dot,ds);
            TextView live=text("라이브",13);live.setTypeface(AppleStyle.font(activity,true));
            live.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            chip.addView(live);
            LinearLayout.LayoutParams cs=new LinearLayout.LayoutParams(-2,dp(30));
            cs.leftMargin=dp(6);
            top.addView(chip,cs);
        }
        title=text("",15);title.setTypeface(AppleStyle.font(activity,true));title.setMaxLines(1);
        title.setPadding(dp(9),0,dp(9),0);
        top.addView(title,new LinearLayout.LayoutParams(0,dp(48),1));
        ImageButton lock=plainIcon(LogosIcons.Icon.LOCK, "화면 잠금");
        lock.setOnClickListener(v->{locked=true;showControls(false);});
        addButton(top,lock,48);
        FrameLayout.LayoutParams tp=new FrameLayout.LayoutParams(-1,-2,Gravity.TOP);
        tp.leftMargin=dp(12);tp.rightMargin=dp(12);tp.topMargin=dp(12);
        layer.addView(top,tp);

        center=row();center.setGravity(Gravity.CENTER);
        center.setPadding(dp(8),dp(2),dp(8),dp(2));
        center.setBackground(background(0x991c1917,999));
        rewind=plainIcon(LogosIcons.Icon.UNDO,"10초 뒤로");
        rewind.setOnClickListener(v->skip(-10000));center.addView(rewind);
        play=plainIcon(LogosIcons.Icon.PLAY,"재생");
        // Spec: center pause 80dp, clearly visible over the video.
        play.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
        play.setPadding(dp(22),dp(22),dp(22),dp(22));
        GradientDrawable playFace=new GradientDrawable();
        playFace.setShape(GradientDrawable.OVAL);
        playFace.setColor((AppleStyle.primaryFill()&0x00ffffff)|0xf2000000);
        play.setBackground(new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x40ffffff),playFace,null));
        play.setImageTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
        play.setOnClickListener(v->{host.togglePlayback();updateControls();scheduleHide();});
        center.addView(play,new LinearLayout.LayoutParams(dp(80),dp(80)));
        forward=plainIcon(LogosIcons.Icon.REDO,"10초 앞으로");
        forward.setOnClickListener(v->skip(10000));center.addView(forward);
        layer.addView(center,new FrameLayout.LayoutParams(-2,-2,Gravity.CENTER));

        bottom=new LinearLayout(activity);bottom.setOrientation(LinearLayout.VERTICAL);
        bottom.setPadding(dp(12),dp(4),dp(12),dp(6));
        bottom.setBackground(background(0x991c1917,24));
        LinearLayout timeline=row();
        time=text("00:00",12);timeline.addView(time,new LinearLayout.LayoutParams(dp(57),dp(42)));
        seek=new SeekBar(activity);seek.setMax(1000);
        seek.setContentDescription("영상 재생 위치");
        seek.setProgressTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
        seek.setThumbTintList(android.content.res.ColorStateList.valueOf(Color.WHITE));
        timeline.addView(seek,new LinearLayout.LayoutParams(0,dp(48),1));
        label=text("00:00",12);label.setGravity(Gravity.RIGHT|Gravity.CENTER_VERTICAL);
        timeline.addView(label,new LinearLayout.LayoutParams(dp(57),dp(42)));
        seek.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onProgressChanged(SeekBar b,int p,boolean user){
                if(user&&canSeek())time.setText(format((int)((long)duration()*p/1000)));
            }
            public void onStartTrackingTouch(SeekBar b){draggingSeek=true;handler.removeCallbacks(hide);}
            public void onStopTrackingTouch(SeekBar b){
                if(canSeek())host.player().seekTo((int)((long)duration()*b.getProgress()/1000));
                draggingSeek=false;updateControls();scheduleHide();
            }
        });
        if(!host.isLive())bottom.addView(timeline,new LinearLayout.LayoutParams(-1,dp(48)));
        LinearLayout actions=row();
        if(host.hasRecordingActions()){
            recordVideo=button("녹화","녹화 시작 또는 중지");
            LogosIcons.start(recordVideo,LogosIcons.Icon.RECORD);
            GradientDrawable red=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
                new int[]{AppleStyle.RECORD_RED,AppleStyle.RECORD_RED_END});
            red.setCornerRadius(dp(999));
            recordVideo.setBackground(new android.graphics.drawable.RippleDrawable(
                android.content.res.ColorStateList.valueOf(0x40ffffff),red,null));
            recordVideo.setTypeface(AppleStyle.font(activity,true));
            recordVideo.setOnClickListener(v->{host.recordVideo();scheduleHide();});addButton(actions,recordVideo,-1);
            recordAudio=button("녹음","음성 녹음 시작 또는 중지");
            LogosIcons.start(recordAudio,LogosIcons.Icon.MIC);
            recordAudio.setOnClickListener(v->{host.recordAudio();scheduleHide();});addButton(actions,recordAudio,-1);
            recordDiscard=button(RecordingDiscardActivity.LABEL,RecordingDiscardActivity.LABEL);
            recordDiscard.setVisibility(View.GONE);
            recordDiscard.setOnClickListener(v->{
                RecordingDiscardActivity.confirm(activity,RecordingService.captureToken());
                scheduleHide();
            });addButton(actions,recordDiscard,-1);
            Button listen=button("듣기", "듣기 모드로 전환");
            LogosIcons.start(listen,LogosIcons.Icon.HEADPHONES);
            listen.setOnClickListener(v->{exit();host.toggleListening();});addButton(actions,listen,-1);
        }
        Button small=button("작은 화면", "작은 화면으로 보기");
        LogosIcons.start(small,LogosIcons.Icon.PIP);
        small.setOnClickListener(v->host.openPip());addButton(actions,small,-1);
        Button settings=button("설정", "전체화면 재생 설정");
        LogosIcons.start(settings,LogosIcons.Icon.SETTINGS);
        settings.setOnClickListener(v->showMenu());addButton(actions,settings,-1);
        bottom.addView(actions,new LinearLayout.LayoutParams(-1,dp(48)));
        FrameLayout.LayoutParams bottomSize=new FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM);
        bottomSize.leftMargin=dp(12);bottomSize.rightMargin=dp(12);bottomSize.bottomMargin=dp(12);
        layer.addView(bottom,bottomSize);
        feedback=text("",17);feedback.setGravity(Gravity.CENTER);feedback.setTypeface(AppleStyle.font(activity,true));
        feedback.setPadding(dp(18),dp(8),dp(18),dp(8));
        feedback.setBackground(background(0xd41c1917,16));feedback.setVisibility(View.GONE);
        layer.addView(feedback,new FrameLayout.LayoutParams(-2,dp(52),Gravity.CENTER));
        unlock=button("잠금 해제","화면 잠금 해제");
        LogosIcons.start(unlock,LogosIcons.Icon.UNLOCK);
        unlock.setOnClickListener(v->{locked=false;showControls(true);});
        FrameLayout.LayoutParams up=new FrameLayout.LayoutParams(dp(120),dp(48),Gravity.LEFT|Gravity.CENTER_VERTICAL);
        up.leftMargin=dp(24);layer.addView(unlock,up);unlock.setVisibility(View.GONE);
    }
    void enter(){
        if(active||pip)return;
        sizeMotion.cancel();
        active=true;locked=false;crop=false;selectedSpeed=1f;lastVideoWidth=-1;lastVideoHeight=-1;
        if(Build.VERSION.SDK_INT>=23)try{
            selectedSpeed=host.currentSpeed();
        }catch(Exception ignored){}
        priorOrientation=activity.getRequestedOrientation();
        priorFlags=activity.getWindow().getDecorView().getSystemUiVisibility();
        if(Build.VERSION.SDK_INT>=30){
            android.view.WindowInsetsController bars=activity.getWindow().getInsetsController();
            if(bars!=null)priorBarsBehavior=bars.getSystemBarsBehavior();
        }
        priorBrightness=activity.getWindow().getAttributes().screenBrightness;
        root.setBackgroundColor(Color.BLACK);normalUi.setVisibility(View.GONE);layer.setVisibility(View.VISIBLE);
        immersive();
        AppleStyle.edgeToEdge(activity,true);
        try{activity.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);}catch(Exception ignored){}
        layoutVideo();layer.post(this::layoutVideo);showControls(true);
        handler.removeCallbacks(refresh);handler.post(refresh);
        if(!activity.getSharedPreferences(PREFS,0).getBoolean("guided",false)){
            activity.getSharedPreferences(PREFS,0).edit().putBoolean("guided",true).apply();
            layer.post(()->message("한 번 누르면 재생 버튼 · 가운데를 아래로 끌면 축소"));
        }
    }
    void exit(){
        if(!active)return;
        sizeMotion.cancel();
        restoreTemporarySpeed();active=false;locked=false;
        handler.removeCallbacks(refresh);handler.removeCallbacks(hide);handler.removeCallbacks(clearFeedback);
        layer.setVisibility(View.GONE);feedback.setVisibility(View.GONE);normalUi.setVisibility(pip?View.GONE:View.VISIBLE);
        root.setBackgroundColor(AppleStyle.CANVAS);
        WindowManager.LayoutParams attrs=activity.getWindow().getAttributes();
        attrs.screenBrightness=priorBrightness;activity.getWindow().setAttributes(attrs);
        restoreSystemBars();
        AppleStyle.applySystemBars(activity);
        AppleStyle.edgeToEdge(activity,false);
        try{activity.setRequestedOrientation(priorOrientation);}catch(Exception ignored){}
        video.setScaleX(1f);video.setScaleY(1f);
        normalUi.requestLayout();
        host.restoreVideoPosition();
        normalUi.post(()->{
            if(!active&&!pip&&!activity.isFinishing()){
                AppleStyle.applySystemBars(activity);
                normalUi.requestLayout();
            }
        });
    }
    void onPictureInPicture(boolean inPip){
        pip=inPip;
        if(pip)sizeMotion.cancel();
        if(!active)return;
        if(pip){restoreTemporarySpeed();layer.setVisibility(View.GONE);AppleStyle.edgeToEdge(activity,true);}
        else{normalUi.setVisibility(View.GONE);layer.setVisibility(View.VISIBLE);immersive();AppleStyle.edgeToEdge(activity,true);layoutVideo();layer.post(this::layoutVideo);showControls(true);}
    }
    void onConfigurationChanged(){if(active&&!pip)layer.post(this::layoutVideo);}
    void destroy(){
        sizeMotion.cancel();
        restoreTemporarySpeed();handler.removeCallbacksAndMessages(null);
        if(active){
            WindowManager.LayoutParams attrs=activity.getWindow().getAttributes();
            attrs.screenBrightness=priorBrightness;activity.getWindow().setAttributes(attrs);
        }
        active=false;
    }
    private void immersive(){
        if(Build.VERSION.SDK_INT>=30){
            android.view.WindowInsetsController bars=activity.getWindow().getInsetsController();
            if(bars!=null){
                bars.setSystemBarsBehavior(android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                bars.hide(android.view.WindowInsets.Type.systemBars());
                return;
            }
        }
        activity.getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_LAYOUT_STABLE|View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION|
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN|View.SYSTEM_UI_FLAG_FULLSCREEN|
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION|View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
    }
    private void restoreSystemBars(){
        if(Build.VERSION.SDK_INT>=30){
            android.view.WindowInsetsController bars=activity.getWindow().getInsetsController();
            if(bars!=null){
                bars.setSystemBarsBehavior(priorBarsBehavior);
                bars.show(android.view.WindowInsets.Type.systemBars());
                return;
            }
        }
        activity.getWindow().getDecorView().setSystemUiVisibility(priorFlags);
    }
    private void layoutVideo(){
        if(!active||pip)return;
        int width=root.getWidth(),height=root.getHeight();if(width<=0||height<=0)return;
        int vw=0,vh=0;
        try{vw=host.videoWidth();vh=host.videoHeight();}catch(Exception ignored){}
        lastVideoWidth=vw;lastVideoHeight=vh;
        int[] rect=FullscreenGesturePolicy.videoRect(width,height,vw,vh,crop);
        FrameLayout.LayoutParams p=new FrameLayout.LayoutParams(rect[2],rect[3]);
        p.leftMargin=rect[0];p.topMargin=rect[1];video.setLayoutParams(p);
        placeChrome(rect[0],rect[1],rect[2],rect[3],width,height);
    }
    private void placeChrome(int left,int top,int videoWidth,int videoHeight,int parentWidth,int parentHeight){
        int pad=dp(10);
        int start=Math.max(left+pad,pad+sideInset(true));
        int end=Math.max(parentWidth-(left+videoWidth)+pad,pad+sideInset(false));
        int above=Math.max(top+pad,pad+verticalInset(true));
        int below=Math.max(parentHeight-(top+videoHeight)+pad,pad+verticalInset(false));
        FrameLayout.LayoutParams topBar=(FrameLayout.LayoutParams)this.top.getLayoutParams();
        topBar.leftMargin=start;topBar.rightMargin=end;topBar.topMargin=above;
        this.top.setLayoutParams(topBar);
        FrameLayout.LayoutParams bottomBar=(FrameLayout.LayoutParams)bottom.getLayoutParams();
        bottomBar.leftMargin=start;bottomBar.rightMargin=end;bottomBar.bottomMargin=below;
        bottom.setLayoutParams(bottomBar);
    }
    private int sideInset(boolean left){
        if(Build.VERSION.SDK_INT<28)return 0;
        android.view.WindowInsets insets=root.getRootWindowInsets();
        if(insets==null)return 0;
        android.view.DisplayCutout cut=insets.getDisplayCutout();
        int cutout=cut==null?0:(left?cut.getSafeInsetLeft():cut.getSafeInsetRight());
        if(Build.VERSION.SDK_INT<30)return cutout;
        android.graphics.Insets bars=insets.getInsets(android.view.WindowInsets.Type.systemBars());
        return Math.max(cutout,left?bars.left:bars.right);
    }
    private int verticalInset(boolean topEdge){
        if(Build.VERSION.SDK_INT<28)return 0;
        android.view.WindowInsets insets=root.getRootWindowInsets();
        if(insets==null)return 0;
        android.view.DisplayCutout cut=insets.getDisplayCutout();
        int cutout=cut==null?0:(topEdge?cut.getSafeInsetTop():cut.getSafeInsetBottom());
        if(Build.VERSION.SDK_INT<30)return cutout;
        android.graphics.Insets bars=insets.getInsets(android.view.WindowInsets.Type.systemBars());
        return Math.max(cutout,topEdge?bars.top:bars.bottom);
    }
    private boolean canSeek(){
        try{return !host.isLive() && host.player()!=null && duration()>0 &&
            host.player().canSeekBackward() && host.player().canSeekForward();}
        catch(Exception ignored){return false;}
    }
    private int duration(){try{return Math.max(0,host.player().getDuration());}catch(Exception e){return 0;}}
    private int position(){try{return Math.max(0,host.player().getCurrentPosition());}catch(Exception e){return 0;}}
    static String format(int ms){
        int s=Math.max(0,ms/1000),h=s/3600;
        return h>0?String.format(Locale.US,"%d:%02d:%02d",h,(s/60)%60,s%60):
            String.format(Locale.US,"%02d:%02d",s/60,s%60);
    }
    private void updateControls(){
        if(!active)return;
        try{
            int vw=host.videoWidth(),vh=host.videoHeight();
            if((vw>0||vh>0)&&(vw!=lastVideoWidth||vh!=lastVideoHeight))layoutVideo();
        }catch(Exception ignored){}
        title.setText(host.title());
        boolean can=canSeek();seek.setEnabled(can);seek.setVisibility(host.isLive()?View.INVISIBLE:View.VISIBLE);
        rewind.setVisibility(can?View.VISIBLE:View.INVISIBLE);forward.setVisibility(can?View.VISIBLE:View.INVISIBLE);
        boolean playing=false;try{playing=host.player()!=null&&host.player().isPlaying();}catch(Exception ignored){}
        LogosIcons.show(play,playing?LogosIcons.Icon.PAUSE:LogosIcons.Icon.PLAY);
        play.setContentDescription(playing?"일시정지":"재생");
        if(host.isLive()){time.setText("라이브");label.setText("");}
        else if(!draggingSeek){
            int d=duration(),p=position();time.setText(format(p));label.setText(d>0?format(d):"--:--");
            seek.setProgress(d>0?(int)Math.min(1000,1000L*p/d):0);
        }
        if(recordVideo!=null&&recordAudio!=null){
            boolean active=RecordingService.activeNow,voice=RecordingService.recordingAudioNow;
            boolean saving=active&&RecordingService.finishingNow;
            recordVideo.setVisibility(active&&voice?View.GONE:View.VISIBLE);
            recordAudio.setVisibility(active&&!voice?View.GONE:View.VISIBLE);
            recordDiscard.setVisibility(active&&!saving?View.VISIBLE:View.GONE);
            recordVideo.setEnabled(!saving);recordAudio.setEnabled(!saving);
            recordVideo.setText(active?(saving?RecordingService.finishingLabel():"중지·저장"):"녹화");
            recordAudio.setText(active?(saving?RecordingService.finishingLabel():"중지·저장"):"녹음");
            recordVideo.setContentDescription(active?"녹화 중지하고 저장":"녹화 시작");
            recordAudio.setContentDescription(active?"녹음 중지하고 저장":"음성 녹음 시작");
            LogosIcons.start(recordVideo,active?LogosIcons.Icon.STOP:LogosIcons.Icon.RECORD);
            LogosIcons.start(recordAudio,active?LogosIcons.Icon.STOP:LogosIcons.Icon.MIC);
        }
    }
    private void skip(int amount){
        if(!canSeek()){message(host.isLive()?"라이브에서는 재생 위치를 바꿀 수 없어요":"이 영상은 이동을 지원하지 않아요");return;}
        int d=duration();long target=(long)position()+amount;
        host.player().seekTo((int)Math.max(0,Math.min((long)d,target)));
        message(amount<0?"10초 뒤로":"10초 앞으로");updateControls();scheduleHide();
    }
    private void showControls(boolean show){
        if(!active||pip)return;
        visible=show&&!locked;
        top.setVisibility(visible?View.VISIBLE:View.GONE);
        center.setVisibility(visible?View.VISIBLE:View.GONE);
        bottom.setVisibility(visible?View.VISIBLE:View.GONE);
        unlock.setVisibility(locked?View.VISIBLE:View.GONE);
        if(visible){updateControls();scheduleHide();}else handler.removeCallbacks(hide);
    }
    private void scheduleHide(){
        handler.removeCallbacks(hide);
        AccessibilityManager am=(AccessibilityManager)activity.getSystemService(Context.ACCESSIBILITY_SERVICE);
        if(active&&!locked&&(am==null||!am.isTouchExplorationEnabled()))handler.postDelayed(hide,4500);
    }
    private void message(String value){
        feedback.setText(value);feedback.setVisibility(View.VISIBLE);
        handler.removeCallbacks(clearFeedback);handler.postDelayed(clearFeedback,1100);
    }
    private void showGuide(){
        if(!active||pip||activity.isFinishing())return;
        handler.removeCallbacks(hide);
        AppleStyle.dialogBuilder(activity,"전체화면 조작법")
            .setMessage("화면을 한 번 누르면 버튼이 보여요.\n\n왼쪽을 위아래로 밀면 밝기, 오른쪽은 소리를 조절해요.\n왼쪽을 두 번 누르면 10초 뒤로, 오른쪽은 10초 앞으로 가요.\n좌우로 밀면 재생 위치를 옮겨요.\n두 손가락을 벌리거나 오므리면 영상 크기가 바뀌어요.\n길게 누르는 동안 두 배로 재생해요.\n\n라이브와 일부 영상에서는 이동이나 속도 조절이 어려울 수 있어요.")
            .setPositiveButton("확인",(d,w)->scheduleHide())
            .setOnCancelListener(d->scheduleHide()).show();
    }
    private void showMenu(){
        handler.removeCallbacks(hide);
        String[] options={"재생 속도",crop?"영상 크기: 화면에 맞추기":"영상 크기: 화면 채우기",
            "화면 밝기 조절","소리 조절",gesturesEnabled?"제스처 끄기":"제스처 켜기",
            "조작법 보기","재생·파일 메뉴"};
        AppleStyle.dialogBuilder(activity,"전체화면 설정").setItems(options,(dialog,which)->{
            if(which==0)chooseSpeed();
            else if(which==1){crop=!crop;layoutVideo();message(crop?"화면 채우기 · 가장자리 잘림":"화면에 맞추기");scheduleHide();}
            else if(which==2)adjustControl(true);
            else if(which==3)adjustControl(false);
            else if(which==4){gesturesEnabled=!gesturesEnabled;activity.getSharedPreferences(PREFS,0).edit().putBoolean("gestures",gesturesEnabled).apply();message(gesturesEnabled?"제스처 켜짐":"제스처 꺼짐");scheduleHide();}
            else if(which==5)showGuide();
            else {exit();host.moreOptions();}
        }).setNegativeButton("닫기",(d,w)->scheduleHide()).setOnCancelListener(d->scheduleHide()).show();
    }
    private void adjustControl(boolean screenBrightness){
        if(!screenBrightness&&audio==null){message("소리를 조절할 수 없어요");scheduleHide();return;}
        SeekBar bar=new SeekBar(activity);
        int max=screenBrightness?100:audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        bar.setMax(Math.max(1,max));
        bar.setProgress(screenBrightness?Math.round(brightness()*100):audio.getStreamVolume(AudioManager.STREAM_MUSIC));
        bar.setContentDescription(screenBrightness?"화면 밝기":"영상 소리");
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onProgressChanged(SeekBar b,int value,boolean user){
                if(!user)return;
                if(screenBrightness){
                    WindowManager.LayoutParams a=activity.getWindow().getAttributes();
                    a.screenBrightness=Math.max(.03f,value/100f);activity.getWindow().setAttributes(a);
                }else try{audio.setStreamVolume(AudioManager.STREAM_MUSIC,value,0);}catch(Exception ignored){}
            }
            public void onStartTrackingTouch(SeekBar b){}
            public void onStopTrackingTouch(SeekBar b){}
        });
        AppleStyle.dialogBuilder(activity,screenBrightness?"화면 밝기":"영상 소리")
            .setView(bar).setPositiveButton("완료",(d,w)->scheduleHide())
            .setOnCancelListener(d->scheduleHide()).show();
    }
    private void chooseSpeed(){
        if(host.isLive()||Build.VERSION.SDK_INT<23||!host.supportsSpeed()){message("이 영상은 재생 속도를 바꿀 수 없어요");scheduleHide();return;}
        try{
            if(host.player()==null||!host.player().isPlaying()){
                message("영상을 재생한 뒤 속도를 바꿔 주세요");scheduleHide();return;
            }
        }catch(Exception ignored){message("재생을 연결하고 있어요");scheduleHide();return;}
        String[] choices={"1배속","1.25배속","1.5배속","2배속"};
        float[] speeds={1f,1.25f,1.5f,2f};
        AppleStyle.dialogBuilder(activity,"재생 속도").setItems(choices,(d,index)->{
            if(applySpeed(speeds[index])){selectedSpeed=speeds[index];message(choices[index]);}
            else message("이 영상은 재생 속도를 바꿀 수 없어요");scheduleHide();
        }).setNegativeButton("닫기",(d,w)->scheduleHide()).setOnCancelListener(d->scheduleHide()).show();
    }
    private boolean applySpeed(float speed){
        if(Build.VERSION.SDK_INT<23||host.isLive())return false;
        try{
            return host.setPlaybackSpeed(speed);
        }catch(Exception ignored){return false;}
    }
    private void restoreTemporarySpeed(){
        if(temporarySpeed){applySpeed(temporaryOldSpeed);temporarySpeed=false;}
    }
    private void changeBrightness(float initial,float dy,int height){
        float value=Math.max(.03f,Math.min(1f,initial-dy/Math.max(1,height)));
        WindowManager.LayoutParams a=activity.getWindow().getAttributes();a.screenBrightness=value;activity.getWindow().setAttributes(a);
        message("밝기  "+Math.round(value*100)+"%");
    }
    private float brightness(){
        float b=activity.getWindow().getAttributes().screenBrightness;if(b>=0)return b;
        try{return Settings.System.getInt(activity.getContentResolver(),Settings.System.SCREEN_BRIGHTNESS)/255f;}
        catch(Exception ignored){return .5f;}
    }
    private void changeVolume(int initial,float dy,int height){
        if(audio==null)return;
        int max=audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        int value=Math.max(0,Math.min(max,initial+Math.round(-dy/Math.max(1,height)*max)));
        try{audio.setStreamVolume(AudioManager.STREAM_MUSIC,value,0);message("소리  "+(max==0?0:Math.round(100f*value/max))+"%");}
        catch(Exception ignored){message("소리를 조절할 수 없어요");}
    }
    private void setupGestures(){
        final GestureDetector tap=new GestureDetector(activity,new GestureDetector.SimpleOnGestureListener(){
            @Override public boolean onDown(MotionEvent e){return true;}
            @Override public boolean onSingleTapConfirmed(MotionEvent e){
                if(locked){unlock.setVisibility(View.VISIBLE);return true;}
                showControls(!visible);return true;
            }
            @Override public boolean onDoubleTap(MotionEvent e){
                if(!gesturesEnabled||locked)return true;
                skip(e.getX()<gestureArea.getWidth()/2f?-10000:10000);return true;
            }
            @Override public void onLongPress(MotionEvent e){
                if(!active||!gesturesEnabled||locked||host.isLive())return;
                temporaryOldSpeed=selectedSpeed;
                if(applySpeed(2f)){temporarySpeed=true;message("2배속 재생 중");}
            }
        });
        final ScaleGestureDetector scale=new ScaleGestureDetector(activity,new ScaleGestureDetector.SimpleOnScaleGestureListener(){
            private float factor;
            @Override public boolean onScaleBegin(ScaleGestureDetector d){factor=1f;return active&&gesturesEnabled&&!locked;}
            @Override public boolean onScale(ScaleGestureDetector d){factor*=d.getScaleFactor();return true;}
            @Override public void onScaleEnd(ScaleGestureDetector d){
                if(factor>1.12f){crop=true;layoutVideo();message("화면 채우기 · 가장자리 잘림");}
                else if(factor<.89f){crop=false;layoutVideo();message("화면에 맞추기");}
            }
        });
        gestureArea.setOnTouchListener(new View.OnTouchListener(){
            float downX,rawX,rawY,initialBrightness;int initialVolume,mode,initialPosition,target;boolean multi;
            final int slop=ViewConfiguration.get(activity).getScaledTouchSlop()*2;
            @Override public boolean onTouch(View view,MotionEvent event){
                if(!active||pip)return false;
                if(sizeMotion.isCommitting())return true;
                int action=event.getActionMasked();
                if(action==MotionEvent.ACTION_DOWN){
                    downX=event.getX();rawX=event.getRawX();rawY=event.getRawY();mode=0;multi=false;
                    sizeMotion.begin();
                    initialPosition=position();target=initialPosition;initialBrightness=brightness();
                    initialVolume=audio==null?0:audio.getStreamVolume(AudioManager.STREAM_MUSIC);
                }
                if(action==MotionEvent.ACTION_POINTER_DOWN){
                    sizeMotion.settle();
                    multi=true;mode=0;restoreTemporarySpeed();
                    MotionEvent cancel=MotionEvent.obtain(event);cancel.setAction(MotionEvent.ACTION_CANCEL);
                    tap.onTouchEvent(cancel);cancel.recycle();
                }
                if(!locked&&gesturesEnabled)scale.onTouchEvent(event);
                if(!multi&&mode==0)tap.onTouchEvent(event);
                if(action==MotionEvent.ACTION_MOVE&&!multi&&!locked&&gesturesEnabled&&!temporarySpeed){
                    float dx=event.getRawX()-rawX,dy=event.getRawY()-rawY;
                    if(mode==0){
                        mode=FullscreenGesturePolicy.drag(dx,dy,downX,view.getWidth(),slop,
                            host.isLive(),canSeek(),gesturesEnabled);
                        if(mode!=0){
                            MotionEvent cancel=MotionEvent.obtain(event);cancel.setAction(MotionEvent.ACTION_CANCEL);
                            tap.onTouchEvent(cancel);cancel.recycle();
                        }
                    }
                    if(mode==1)changeBrightness(initialBrightness,dy,view.getHeight());
                    else if(mode==2)changeVolume(initialVolume,dy,view.getHeight());
                    else if(mode==3){target=FullscreenGesturePolicy.seekTarget(initialPosition,duration(),dx,view.getWidth());message("이동  "+format(target));}
                    else if(mode==FullscreenGesturePolicy.SHRINK)sizeMotion.follow(Math.max(0,dy));
                }
                if(action==MotionEvent.ACTION_UP){
                    if(mode==FullscreenGesturePolicy.SHRINK &&
                       FullscreenGesturePolicy.resizeDirection(event.getRawX()-rawX,event.getRawY()-rawY,dp(48))>0){
                        sizeMotion.commit(1,()->{
                            exit();
                            sizeMotion.arrive(1);
                        });
                        return true;
                    }
                    sizeMotion.settle();
                    if(mode==3&&canSeek())host.player().seekTo(target);
                    restoreTemporarySpeed();if(mode!=0)updateControls();
                }else if(action==MotionEvent.ACTION_CANCEL){
                    sizeMotion.settle();
                    restoreTemporarySpeed();
                }
                return true;
            }
        });
        gestureArea.setOnClickListener(v->showControls(!visible));
    }
}
