package com.church.recordmod;

import android.content.Context;
import android.net.Uri;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.widget.MediaController;

/**
 * Stable rendering surface for the app-wide PlaybackSessionService.
 * UI recreation/detach NEVER destroys the underlying stream or audio.
 */
public final class PersistentVideoSurface extends SurfaceView
        implements MediaController.MediaPlayerControl, SurfaceHolder.Callback {
    private Uri source;
    private String title="연세중앙교회 영상";
    private boolean live;
    private boolean surfaceReady;
    private MediaController controller;
    /** Session callbacks; the argument is the session's current load token (see PlaybackSessionService.getMedia()). */
    public interface OnPreparedListener{void onPrepared(Object session);}
    public interface OnErrorListener{boolean onError(Object session,int what,int extra);}
    public interface OnCompletionListener{void onCompletion(Object session);}
    private OnPreparedListener onPrepared;
    private OnErrorListener onError;
    private OnCompletionListener onCompletion;
    private boolean lastPreparedDispatched;
    private boolean disposed;

    public PersistentVideoSurface(Context context){
        super(context);
        setFocusable(true);
        setFocusableInTouchMode(true);
        getHolder().addCallback(this);
    }
    public void setSessionDetails(String title,boolean live){
        this.title=title==null?"연세중앙교회 영상":title;
        this.live=live;
    }
    public void setVideoURI(Uri newUri){
        setVideoURI(newUri,null);
    }
    public void setVideoURI(Uri newUri,String sermonResumeKey){
        source=newUri;
        if(newUri!=null && !disposed){
            lastPreparedDispatched=false;
            PlaybackSessionService.attachView(this);
            PlaybackSessionService.start(getContext(),newUri.toString(),title,live,sermonResumeKey);
        }
    }
    public void setMediaController(MediaController newController){
        controller=newController;
        if(controller!=null){
            controller.setMediaPlayer(this);
            controller.setAnchorView(this);
        }
    }
    public void setOnPreparedListener(OnPreparedListener listener){
        onPrepared=listener;
        PlaybackSessionService service=PlaybackSessionService.get();
        if(service!=null&&service.isPrepared()&&service.getMedia()!=null)
            post(()->onSessionReady(service.getMedia()));
    }
    public void setOnErrorListener(OnErrorListener listener){onError=listener;}
    public void setOnCompletionListener(OnCompletionListener listener){onCompletion=listener;}

    @Override protected void onAttachedToWindow(){
        super.onAttachedToWindow();
        if(!disposed){
            AppLog.i("LogosboxPlayer","VIEW_ATTACH owner="+PlaybackSessionService.ownerName(this)+PlaybackSessionService.stateSummary());
            PlaybackSessionService.attachView(this);
        }
    }
    @Override protected void onDetachedFromWindow(){
        AppLog.i("LogosboxPlayer","VIEW_DETACH owner="+PlaybackSessionService.ownerName(this)+PlaybackSessionService.stateSummary());
        PlaybackSessionService.removeView(this);
        super.onDetachedFromWindow();
    }
    @Override public void surfaceCreated(SurfaceHolder holder){
        surfaceReady=true;
        if(!disposed){
            AppLog.i("LogosboxPlayer","SURFACE_CREATED owner="+PlaybackSessionService.ownerName(this)+PlaybackSessionService.stateSummary());
            PlaybackSessionService.attachView(this);
        }
    }
    @Override public void surfaceChanged(SurfaceHolder holder,int format,int width,int height){
        surfaceReady=true;
        if(!disposed)PlaybackSessionService.attachView(this);
    }
    @Override public void surfaceDestroyed(SurfaceHolder holder){
        surfaceReady=false;
        AppLog.i("LogosboxPlayer","SURFACE_DESTROYED owner="+PlaybackSessionService.ownerName(this)+PlaybackSessionService.stateSummary());
        // An older Activity can lose its surface after Home has attached a
        // new one. Detach only if THIS view still owns the service surface.
        PlaybackSessionService.removeView(this);
    }
    boolean hasSurface(){
        return surfaceReady && getHolder().getSurface()!=null &&
               getHolder().getSurface().isValid();
    }
    public void onSessionChanged(PlaybackSessionService service){
        if(disposed||service==null)return;
        if(service.isPrepared()&&!lastPreparedDispatched&&service.getMedia()!=null)
            onSessionReady(service.getMedia());
    }
    public void onSessionReady(Object p){
        if(disposed || p==null || lastPreparedDispatched)return;
        PlaybackSessionService service=PlaybackSessionService.get();
        if(service==null||!service.isPrepared()||service.getMedia()!=p||
                (source!=null&&!service.isCurrentSource(source.toString())))return;
        // The listener can be set after a running session has already prepared.
        if(onPrepared==null)return;
        lastPreparedDispatched=true;
        onPrepared.onPrepared(p);
    }
    public void onSessionError(Object p,int what,int extra){
        lastPreparedDispatched=false;
        if(onError!=null&&p!=null)onError.onError(p,what,extra);
    }
    public void onSessionComplete(Object p){
        if(onCompletion!=null&&p!=null)onCompletion.onCompletion(p);
    }
    public void disposeSurface(){
        disposed=true;
        PlaybackSessionService.removeView(this);
        controller=null;onPrepared=null;onError=null;onCompletion=null;
    }
    /** Only explicit user action may stop this playback session. */
    public void stopPlayback(){
        PlaybackSessionService.command(getContext(),PlaybackSessionService.ACTION_STOP);
    }
    @Override public void start(){
        PlaybackSessionService session=PlaybackSessionService.get();
        if(session!=null)session.userResume();
        else if(source!=null)PlaybackSessionService.start(getContext(),source.toString(),title,live);
    }
    @Override public void pause(){
        PlaybackSessionService session=PlaybackSessionService.get();
        if(session!=null)session.userPause();
    }
    @Override public int getDuration(){
        PlaybackSessionService session=PlaybackSessionService.get();
        return session==null?0:session.getDuration();
    }
    @Override public int getCurrentPosition(){
        PlaybackSessionService session=PlaybackSessionService.get();
        return session==null?0:session.getPosition();
    }
    @Override public void seekTo(int position){
        PlaybackSessionService session=PlaybackSessionService.get();
        if(session!=null)session.seek(position);
    }
    @Override public boolean isPlaying(){
        PlaybackSessionService session=PlaybackSessionService.get();
        return session!=null&&session.isPlaying();
    }
    @Override public int getBufferPercentage(){
        PlaybackSessionService session=PlaybackSessionService.get();
        return session==null?0:session.getBufferPercentage();
    }
    @Override public boolean canPause(){return true;}
    @Override public boolean canSeekBackward(){return !live;}
    @Override public boolean canSeekForward(){return !live;}
    @Override public int getAudioSessionId(){
        PlaybackSessionService service=PlaybackSessionService.get();
        return service==null?0:service.getAudioSessionId();
    }
}
