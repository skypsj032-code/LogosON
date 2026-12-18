package com.church.recordmod;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.content.res.Configuration;
import android.os.Handler;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.PixelCopy;
import android.view.View;
import android.widget.ImageButton;
import android.widget.ImageView;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Small video surface for the shared foreground playback session. */
final class MiniPlaybackBar extends LinearLayout {
    private final Paint trim=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Activity activity;
    private final FrameLayout videoHost;
    private final LinearLayout info;
    private final TextView title,subtitle;
    private final ImageView audioSymbol;
    private final ImageButton toggle,close;
    private final PlaybackSizeGesture resize;
    private PersistentVideoSurface surface;
    private ImageView frozenFrame;
    private Bitmap pausedFrame;
    private String pausedUrl;
    private int pausedPosition;
    private boolean pipLayout,opening,imeHidden;
    private int openRequest;
    private final Runnable captureThumbnail=this::captureThumbnailNow;
    MiniPlaybackBar(Activity activity){
        super(activity);this.activity=activity;
        setOrientation(HORIZONTAL);setGravity(Gravity.CENTER_VERTICAL);
        setPadding(dp(12),dp(11),dp(8),dp(6));setBackgroundColor(AppleStyle.SURFACE);
        setContentDescription("재생 중인 영상 미니 플레이어");
        videoHost=new FrameLayout(activity);
        videoHost.setBackground(AppleStyle.rounded(activity,Color.BLACK,10));
        videoHost.setClipToOutline(true);
        audioSymbol=LogosIcons.image(activity, LogosIcons.Icon.HEADPHONES, AppleStyle.ACCENT);
        audioSymbol.setBackgroundColor(AppleStyle.SOFT_RED);
        audioSymbol.setPadding(dp(12),dp(8),dp(12),dp(8));
        videoHost.setContentDescription("영상 재생 화면 열기");
        resize=new PlaybackSizeGesture(new PlaybackDragMotion(this,true),()->{openCause="mini swipe-up";openPlayer();},null);
        audioSymbol.setVisibility(GONE);
        videoHost.addView(audioSymbol,new FrameLayout.LayoutParams(-1,-1));
        addView(videoHost,thumbnailSize());
        info=new LinearLayout(activity);info.setOrientation(VERTICAL);
        info.setPadding(dp(10),0,dp(5),0);info.setGravity(Gravity.CENTER_VERTICAL);
        title=AppleStyle.label(activity,"재생 중인 영상",14,AppleStyle.INK,true);
        title.setMaxLines(2);title.setEllipsize(TextUtils.TruncateAt.END);
        subtitle=AppleStyle.label(activity,"재생 화면 열기",12,AppleStyle.SECONDARY,false);
        subtitle.setSingleLine(true);subtitle.setEllipsize(TextUtils.TruncateAt.END);
        info.addView(title);info.addView(subtitle);
        addView(info,new LayoutParams(0,LayoutParams.WRAP_CONTENT,1));
        info.setContentDescription("재생 화면 열기");
        info.setOnClickListener(v->openPlayer());
        info.setOnTouchListener(resize);
        videoHost.setOnClickListener(v->openPlayer());
        videoHost.setOnTouchListener(resize);
        toggle=LogosIcons.button(activity, LogosIcons.Icon.PAUSE, "일시정지");
        AppleStyle.quietAction(toggle,false);
        toggle.setOnClickListener(v->{
            PlaybackSessionService s=PlaybackSessionService.get();
            PlaybackSessionService.trace("MINI_TOGGLE","cause=mini play/pause button");
            if(s!=null){if(s.isPlaying())s.userPause();else s.userResume();}
            refresh();refreshPip();
        });
        addView(toggle,new LayoutParams(dp(48),dp(48)));
        close=LogosIcons.button(activity, LogosIcons.Icon.CLOSE, "미니 플레이어 닫고 재생 종료");
        AppleStyle.quietAction(close,false);
        close.setOnClickListener(v->{
            PlaybackSessionService.trace("MINI_CLOSE","cause=mini close button (stops playback)");
            PlaybackSessionService.command(activity,PlaybackSessionService.ACTION_STOP);
            clearPausedFrame();resetAfterOpen();
            MiniPlaybackThumbnail.clear();
            releaseSurface();setVisibility(GONE);refreshPip();
        });
        addView(close,new LayoutParams(dp(48),dp(48)));
        setVisibility(GONE);
    }
    private void refreshPip(){
        if(activity instanceof MobileHomeActivity)((MobileHomeActivity)activity).refreshMiniPipParams();
    }
    private int dp(float n){return AppleStyle.dp(activity,n);}
    @Override protected void dispatchDraw(Canvas canvas){
        super.dispatchDraw(canvas);
        if(pipLayout)return;
        trim.setColor(AppleStyle.SEPARATOR);
        canvas.drawRect(0,0,getWidth(),1,trim);
        trim.setColor(AppleStyle.TERTIARY);
        int center=getWidth()/2;
        canvas.drawRoundRect(center-dp(13),dp(4),center+dp(13),dp(7),dp(2),dp(2),trim);
    }
    private LayoutParams thumbnailSize(){
        if(pipLayout)return new LayoutParams(-1,-1);
        int width=getResources().getConfiguration().screenWidthDp<360?96:116;
        return new LayoutParams(dp(width),dp(width*9/16f));
    }
    @Override protected void onConfigurationChanged(Configuration configuration){
        super.onConfigurationChanged(configuration);
        videoHost.setLayoutParams(thumbnailSize());
    }
    private String openCause="mini tap";
    private void openPlayer(){
        if(opening)return;
        PlaybackSessionService.trace("MINI_TO_PLAYER","cause="+openCause+" from="+activity.getClass().getSimpleName());
        openCause="mini tap";
        opening=true;
        int request=++openRequest;
        String sourceUrl=PlaybackSessionService.sessionUrl();
        PersistentVideoSurface source=surface;
        Handler callback=getHandler();
        if(source==null||!PlaybackDragMotion.animationsEnabled(this)){
            finishOpen(request,sourceUrl,null,null);
            return;
        }
        Rect origin=MiniVideoHandoff.boundsOnScreen(source);
        Bitmap retained=matchesPausedFrame(PlaybackSessionService.get())?pausedFrame:null;
        if(retained!=null||!source.hasSurface()||callback==null){
            finishOpen(request,sourceUrl,origin,retained);
            return;
        }
        int width=Math.max(1,Math.min(320,origin.width()));
        int height=Math.max(1,Math.min(180,origin.height()));
        Bitmap frame=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
        Runnable fallback=()->finishOpen(request,sourceUrl,null,null);
        callback.postDelayed(fallback,130);
        try{
            PixelCopy.request(source,frame,result->{
                callback.removeCallbacks(fallback);
                if(result==PixelCopy.SUCCESS)finishOpen(request,sourceUrl,origin,frame);
                else fallback.run();
            },callback);
        }catch(IllegalArgumentException unavailable){
            callback.removeCallbacks(fallback);
            fallback.run();
        }
    }
    private void finishOpen(int request,String sourceUrl,Rect origin,Bitmap frame){
        if(request!=openRequest)return;
        openRequest++;
        if(!hasWindowFocus()||sourceUrl==null||!sourceUrl.equals(PlaybackSessionService.sessionUrl())){
            resetAfterOpen();
            return;
        }
        if(frame!=null){
            PlaybackSessionService session=PlaybackSessionService.get();
            if(session!=null&&session.isPausedByUser()){
                pausedUrl=sourceUrl;
                pausedPosition=session.getPosition();
                pausedFrame=frame;
            }
            showFrame(frame);
        }
        PlaybackSessionService session=PlaybackSessionService.get();
        if(session==null){resetAfterOpen();return;}
        Intent player=new Intent(activity,MobilePlayerActivity.class);
        player.putExtra(PlaybackSource.isSaved(sourceUrl)?"savedVideoUrl":session.isLive()?"liveUrl":"bannerUrl",sourceUrl);
        player.putExtra("session_title",session.getTitle());
        player.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        MiniVideoHandoff.attach(player,origin,frame);
        LogosMotion.start(activity,player,frame==null);
    }
    private boolean matchesPausedFrame(PlaybackSessionService session){
        return pausedFrame!=null&&session!=null&&session.isPausedByUser()&&!session.isListeningMode()&&
            pausedUrl.equals(PlaybackSessionService.sessionUrl())&&pausedPosition==session.getPosition();
    }
    private void showFrame(Bitmap frame){
        if(frozenFrame==null){
            frozenFrame=new ImageView(activity);
            frozenFrame.setScaleType(ImageView.ScaleType.FIT_CENTER);
            frozenFrame.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
            videoHost.addView(frozenFrame,new FrameLayout.LayoutParams(-1,-1));
        }
        frozenFrame.setImageBitmap(frame);
    }
    void resetAfterOpen(){
        openRequest++;
        opening=false;
        resize.cancel();
        clearFrame();
    }
    private void clearFrame(){
        if(frozenFrame!=null){
            videoHost.removeView(frozenFrame);
            frozenFrame=null;
        }
    }
    private void clearPausedFrame(){
        pausedFrame=null;
        pausedUrl=null;
    }
    void setImeHidden(boolean hidden){
        imeHidden=hidden;
        refresh();
    }
    void refresh(){
        PlaybackSessionService session=PlaybackSessionService.get();
        boolean active=session!=null&&PlaybackSessionService.hasSession()&&!MobilePlayerActivity.hasActivePip();
        if(!active){clearPausedFrame();resetAfterOpen();releaseSurface();
            MiniPlaybackThumbnail.clear();setVisibility(GONE);return;}
        setVisibility(imeHidden&&!pipLayout?GONE:VISIBLE);
        String sessionUrl=PlaybackSessionService.sessionUrl();
        videoHost.setContentDescription(session.isListeningMode()?"듣기 모드 재생 화면 열기":"영상 재생 화면 열기");
        title.setText(MobilePlayerActivity.wordWrap(session.getTitle()));
        String position=session.isLive()?"라이브":clock(session.getPosition());
        String state=session.isListeningMode()?"듣기 모드":session.isPlaying()?"":"일시정지";
        if(state.isEmpty())subtitle.setText(position);
        else subtitle.setText(getResources().getConfiguration().screenWidthDp<360?state:state+" · "+position);
        LogosIcons.show(toggle, session.isPlaying()?LogosIcons.Icon.PAUSE:LogosIcons.Icon.PLAY);
        toggle.setContentDescription(session.isPlaying()?"일시정지":"재생");
        if(session.isListeningMode()){
            releaseSurface();
            audioSymbol.setVisibility(VISIBLE);
        }else if(surface==null){
            audioSymbol.setVisibility(GONE);
            android.util.Log.i("LogosboxPlayer","MINI_CREATE_SURFACE");
            surface=new PersistentVideoSurface(activity);
            surface.setContentDescription("재생 중인 영상 화면");
            surface.setOnClickListener(v->openPlayer());
            if(!pipLayout)surface.setOnTouchListener(resize);
            videoHost.addView(surface,new FrameLayout.LayoutParams(-1,-1));
        }
        if(!opening){
            if(!pipLayout&&matchesPausedFrame(session)){
                if(frozenFrame==null)showFrame(pausedFrame);
            }else if(!pipLayout){
                clearPausedFrame();
                Bitmap cached=MiniPlaybackThumbnail.get(sessionUrl);
                if(cached!=null)showFrame(cached);
                else clearFrame();
                scheduleThumbnailCapture();
            }else{
                clearPausedFrame();
                clearFrame();
            }
        }
    }
    private void scheduleThumbnailCapture(){
        Handler callback=getHandler();
        if(callback==null)return;
        callback.removeCallbacks(captureThumbnail);
        callback.postDelayed(captureThumbnail,90);
    }
    private void captureThumbnailNow(){
        if(surface==null||!surface.hasSurface()||pipLayout||opening)return;
        String sessionUrl=PlaybackSessionService.sessionUrl();
        if(sessionUrl==null||sessionUrl.isEmpty())return;
        Handler callback=getHandler();
        if(callback==null)return;
        int width=Math.max(1,Math.min(160,surface.getWidth()));
        int height=Math.max(1,Math.min(90,surface.getHeight()));
        Bitmap frame=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
        try{
            PixelCopy.request(surface,frame,result->{
                if(result==PixelCopy.SUCCESS){
                    MiniPlaybackThumbnail.remember(sessionUrl,frame);
                    if(!opening&&getVisibility()==VISIBLE&&!matchesPausedFrame(PlaybackSessionService.get()))
                        showFrame(frame);
                }else frame.recycle();
            },callback);
        }catch(IllegalArgumentException unavailable){
            frame.recycle();
        }
    }
    private String clock(int ms){
        long seconds=Math.max(0,ms)/1000L;
        return String.format(java.util.Locale.US,"%02d:%02d",seconds/60,seconds%60);
    }
    void releaseSurface(){
        if(surface!=null){
            android.util.Log.i("LogosboxPlayer","MINI_RELEASE_SURFACE");
            surface.disposeSurface();videoHost.removeView(surface);surface=null;
        }
    }
    View videoView(){return surface==null?videoHost:surface;}
    void setPipLayout(boolean enabled){
        resetAfterOpen();
        pipLayout=enabled;
        videoHost.setOnTouchListener(enabled?null:resize);
        if(surface!=null)surface.setOnTouchListener(enabled?null:resize);
        info.setVisibility(enabled?GONE:VISIBLE);toggle.setVisibility(enabled?GONE:VISIBLE);
        close.setVisibility(enabled?GONE:VISIBLE);
        setPadding(enabled?0:dp(12),enabled?0:dp(11),enabled?0:dp(8),enabled?0:dp(6));
        setBackgroundColor(enabled?Color.BLACK:AppleStyle.SURFACE);
        videoHost.setLayoutParams(thumbnailSize());
        if(enabled)refresh();
    }
}
