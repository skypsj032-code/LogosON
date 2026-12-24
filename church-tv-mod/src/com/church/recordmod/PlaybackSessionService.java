package com.church.recordmod;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.media.MediaMetadata;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.SystemClock;
import android.os.IBinder;
import android.os.Looper;
import android.util.Log;
import android.view.SurfaceHolder;
import android.view.View;
import android.widget.Toast;
import androidx.media3.common.AudioAttributes;
import androidx.media3.common.C;
import androidx.media3.common.MediaItem;
import androidx.media3.common.MimeTypes;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.PlaybackParameters;
import androidx.media3.common.Player;
import androidx.media3.common.VideoSize;
import androidx.media3.datasource.DefaultDataSource;
import androidx.media3.datasource.DefaultHttpDataSource;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.analytics.AnalyticsListener;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import java.lang.ref.WeakReference;
import java.util.Locale;

/**
 * One foreground Media3 ExoPlayer owns the stream for the entire session (5.26.114).
 * Video surfaces are only attached/detached (setVideoSurfaceHolder /
 * clearVideoSurfaceHolder); ExoPlayer's audio renderer is independent of the
 * surface, so player <-> mini player switches never pause, flush or rebuild audio.
 * The player outlives home/settings/portrait transitions.
 */
public final class PlaybackSessionService extends Service {
    public static final String ACTION_PLAY="com.church.recordmod.SESSION_PLAY";
    public static final String ACTION_PAUSE="com.church.recordmod.SESSION_PAUSE";
    public static final String ACTION_RESUME="com.church.recordmod.SESSION_RESUME";
    public static final String ACTION_TOGGLE="com.church.recordmod.SESSION_TOGGLE";
    public static final String ACTION_STOP="com.church.recordmod.SESSION_STOP";
    public static final String ACTION_PIP_LISTEN="com.church.recordmod.PIP_LISTEN";
    public static final String ACTION_RECORD_VIDEO="com.church.recordmod.SESSION_RECORD_VIDEO";
    public static final String ACTION_RECORD_AUDIO="com.church.recordmod.SESSION_RECORD_AUDIO";
    public static final String EXTRA_URL="session_url";
    public static final String EXTRA_TITLE="session_title";
    public static final String EXTRA_LIVE="session_live";
    public static final String EXTRA_RESUME_KEY="session_sermon_resume_key";
    private static final String EXTRA_POSITION="session_handoff_position";
    private static final String EXTRA_SAVED="session_saved_handoff";
    private static final String CHANNEL="church_playback_session_v5";
    private static final int NOTIFY_ID=9611;
    private static final String PREFS="church_playback_session_state";
    private static final String TAG="ChurchSession";
    private static volatile PlaybackSessionService active;
    private static SavedPlaybackRecovery.Result pendingRecovery;
    private static WeakReference<PersistentVideoSurface> currentView=
        new WeakReference<PersistentVideoSurface>(null);

    private final Handler main=new Handler(Looper.getMainLooper());
    private ExoPlayer media;
    /** Identity of the current load; replaces the old per-load MediaPlayer identity. */
    private Object mediaToken;
    private boolean forceHls;
    private boolean completionHandled;
    private int playerSerial;
    private String surfaceOwner="none";
    private long rebufferStartMs;
    private long lastDiscontinuityMs;
    private long lastUnderrunLogMs;
    private volatile boolean cachedPlaying;
    private volatile int cachedPosition;
    private volatile int cachedDuration;
    private MediaSession mediaSession;
    private SavedPlaybackRecovery.Result ownedRecovery;
    private SurfaceHolder surface;
    private String currentUrl;
    private String currentTitle="연세중앙교회 영상";
    private boolean live;
    private boolean listeningMode;
    // Listening mode continues with the next replay (A ambient feature 2). The player screen hands
    // over its Intent; the next item is chosen with the same rules as the visual 10s autoplay.
    private Intent listenQueue,pendingListenNext;
    private long listenAdvanceAt;
    private final Runnable listenAdvance=this::advanceListening;
    private boolean pipListeningExitInProgress;
    private boolean manuallyPaused;
    private boolean ready;
    private boolean videoRendered;
    private boolean destroyed;
    private int retries;
    private int prepareFailureRetries;
    private int resumePosition;
    private String sermonResumeKey;
    private long lastPersist;
    private final Runnable heartbeat=new Runnable(){
        @Override public void run(){
            if(destroyed || media==null)return;
            long now=System.currentTimeMillis();
            if(now-lastPersist>=12000){
                savePlaybackSnapshot();lastPersist=now;
            }
            main.postDelayed(this,6000);
        }
    };

    public static PlaybackSessionService get(){return active;}
    public static void attachView(PersistentVideoSurface view){
        currentView=new WeakReference<PersistentVideoSurface>(view);
        PlaybackSessionService srv=active;
        if(srv!=null){
            // Keep the current display until the incoming surface is ready.
            // Its own destruction callback handles any necessary detach.
            srv.surfaceOwner=ownerName(view);
            if(view.hasSurface())srv.attach(view.getHolder());
            srv.dispatchState();
        }
    }
    static String ownerName(View view){
        try{return view.getContext().getClass().getSimpleName();}catch(Exception e){return "?";}
    }
    /** Log a screen transition / user action with the state before it and again 1.5 s after it. */
    public static void trace(String event,String cause){
        PlaybackSessionService srv=active;
        if(srv==null){AppLog.i("LogosboxPlayer",event+" cause="+cause+" session=none");return;}
        srv.traceInstance(event,cause);
    }
    /** " live=.. pos=.." summary of the running session for log lines (main thread). */
    public static String stateSummary(){
        PlaybackSessionService srv=active;
        return srv==null?" session=none":srv.ctx();
    }
    private void traceInstance(final String event,final String cause){
        AppLog.i("LogosboxPlayer",event+" cause="+cause+ctx());
        main.postDelayed(()->{
            if(!destroyed&&active==this)AppLog.i("LogosboxPlayer","POS_AFTER "+event+" (+1500ms)"+ctx());
        },1500);
    }
    private String ctx(){
        String state="NONE";
        try{
            if(media!=null&&onMainThread()){
                int s=media.getPlaybackState();
                state=s==Player.STATE_IDLE?"IDLE":s==Player.STATE_BUFFERING?"BUFFERING":
                    s==Player.STATE_READY?"READY":s==Player.STATE_ENDED?"ENDED":String.valueOf(s);
                state+=" pwr="+media.getPlayWhenReady();
            }
        }catch(Exception ignored){}
        return " live="+live+" player#"+playerSerial+" state="+state+" playing="+cachedPlaying
            +" pos="+(onMainThread()?computePosition():cachedPosition)+"ms listen="+listeningMode
            +" paused="+manuallyPaused+" surface="+surfaceOwner;
    }
    private static String stateName(int s){
        return s==Player.STATE_IDLE?"IDLE":s==Player.STATE_BUFFERING?"BUFFERING":
            s==Player.STATE_READY?"READY":s==Player.STATE_ENDED?"ENDED":String.valueOf(s);
    }
    private static String discontinuityName(int r){
        switch(r){
            case Player.DISCONTINUITY_REASON_AUTO_TRANSITION:return "AUTO_TRANSITION";
            case Player.DISCONTINUITY_REASON_SEEK:return "SEEK";
            case Player.DISCONTINUITY_REASON_SEEK_ADJUSTMENT:return "SEEK_ADJUSTMENT";
            case Player.DISCONTINUITY_REASON_SKIP:return "SKIP";
            case Player.DISCONTINUITY_REASON_REMOVE:return "REMOVE";
            case Player.DISCONTINUITY_REASON_INTERNAL:return "INTERNAL";
            default:return String.valueOf(r);
        }
    }
    private static String playWhenReadyName(int r){
        switch(r){
            case Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST:return "USER_REQUEST";
            case Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_FOCUS_LOSS:return "AUDIO_FOCUS_LOSS";
            case Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_BECOMING_NOISY:return "AUDIO_BECOMING_NOISY";
            case Player.PLAY_WHEN_READY_CHANGE_REASON_REMOTE:return "REMOTE";
            case Player.PLAY_WHEN_READY_CHANGE_REASON_END_OF_MEDIA_ITEM:return "END_OF_MEDIA_ITEM";
            case Player.PLAY_WHEN_READY_CHANGE_REASON_SUPPRESSED_TOO_LONG:return "SUPPRESSED_TOO_LONG";
            default:return String.valueOf(r);
        }
    }
    public static void removeView(PersistentVideoSurface view){
        if(currentView.get()==view)currentView.clear();
        PlaybackSessionService srv=active;
        if(srv==null)return;
        SurfaceHolder lost=view.getHolder();
        if(srv.surface!=lost)return;
        PersistentVideoSurface keeper=currentView.get();
        if(keeper!=null&&keeper!=view&&keeper.hasSurface()){
            playerLog("SURFACE_HANDOFF from="+ownerName(view)+" to="+ownerName(keeper));
            srv.surfaceOwner=ownerName(keeper);
            srv.attach(keeper.getHolder());
            return;
        }
        // No replacement yet: release only the video output, synchronously, before
        // this SurfaceView's native surface is destroyed. Audio keeps playing.
        srv.surfaceOwner=ownerName(view)+"(gone)";
        srv.detachSurface(lost);
    }
    public static void start(Context context,String url,String title,boolean live){
        start(context,url,title,live,null);
    }
    public static void start(Context context,String url,String title,boolean live,String resumeKey){
        Intent request=new Intent(context,PlaybackSessionService.class);
        request.setAction(ACTION_PLAY).putExtra(EXTRA_URL,url)
            .putExtra(EXTRA_TITLE,title).putExtra(EXTRA_LIVE,live);
        if(resumeKey!=null&&!resumeKey.isEmpty())
            request.putExtra(EXTRA_RESUME_KEY,resumeKey);
        CoverNowPlayingActivity.rememberStream(context,url,title,live);
        ForegroundServiceStarts.launch(context,request);
    }
    /** Transfer a saved video at its current position without modifying it. */
    public static void startSaved(Context context,String url,String title,int position,
                                  SavedPlaybackRecovery.Result recovery){
        if(!PlaybackSource.isSaved(url))throw new IllegalArgumentException("저장 영상 주소 오류");
        if(pendingRecovery!=null&&pendingRecovery!=recovery)pendingRecovery.deleteTemporary();
        pendingRecovery=recovery;
        Intent request=new Intent(context,PlaybackSessionService.class);
        request.setAction(ACTION_PLAY).putExtra(EXTRA_URL,url).putExtra(EXTRA_TITLE,title)
            .putExtra(EXTRA_LIVE,false).putExtra(EXTRA_POSITION,Math.max(0,position))
            .putExtra(EXTRA_SAVED,true);
        if(!ForegroundServiceStarts.launch(context,request)){
            pendingRecovery=null;
            throw new IllegalStateException("재생 세션을 백그라운드에서 시작하지 못했습니다");
        }
    }
    public static void command(Context context,String action){
        Intent i=new Intent(context,PlaybackSessionService.class);
        i.setAction(action);
        // Only send commands to an already running service.
        if(active!=null)context.startService(i);
    }
    public static boolean hasSession(){
        return active!=null && active.currentUrl!=null;
    }
    public static String sessionUrl(){
        return active==null?null:active.currentUrl;
    }
    public static void recordingStateChanged(){
        PlaybackSessionService session=active;
        if(session!=null)session.main.post(()->{
            if(active==session)session.refreshNotification();
        });
    }

    @Override public void onCreate(){
        super.onCreate();
        active=this;destroyed=false;
        mediaSession=new MediaSession(this,"연세중앙교회 영상");
        mediaSession.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS|
            MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS);
        mediaSession.setCallback(new MediaSession.Callback(){
            @Override public void onPlay(){userResume();}
            @Override public void onPause(){userPause();}
            @Override public void onStop(){stopByUser();}
            @Override public void onSeekTo(long pos){seek((int)Math.max(0,Math.min(Integer.MAX_VALUE,pos)));}
            @Override public void onCustomAction(String action,Bundle extras){
                if(ACTION_RECORD_VIDEO.equals(action))recordFromNotification(false);
                else if(ACTION_RECORD_AUDIO.equals(action))recordFromNotification(true);
            }
        });
        mediaSession.setActive(true);
        // A video surface may already exist when Android starts the service.
        // Attach it before preparing the player to avoid a black frame.
        PersistentVideoSurface view=currentView.get();
        if(view!=null && view.hasSurface())attach(view.getHolder());
        if(Build.VERSION.SDK_INT>=26){
            NotificationManager manager=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
            manager.createNotificationChannel(new NotificationChannel(CHANNEL,
                "연세중앙교회 끊김 없는 영상 재생",NotificationManager.IMPORTANCE_LOW));
        }
    }

    @Override public int onStartCommand(Intent intent,int flags,int startId){
        String action=intent==null?null:intent.getAction();
        if(action!=null)AppLog.i(TAG,"COMMAND "+action.substring(action.lastIndexOf('.')+1)+ctx());
        if(ACTION_STOP.equals(action)){
            stopByUser();
            return START_NOT_STICKY;
        }
        if(ACTION_PIP_LISTEN.equals(action)){
            if(currentUrl==null){abortForegroundExit("재생 중인 영상이 없어요");return START_NOT_STICKY;}
            listenFromPip();return START_STICKY;
        }
        if(ACTION_RECORD_VIDEO.equals(action)||ACTION_RECORD_AUDIO.equals(action)){
            recordFromNotification(ACTION_RECORD_AUDIO.equals(action));
            if(currentUrl==null){abortForegroundExit("재생 중인 영상이 없어요");return START_NOT_STICKY;}
            return START_STICKY;
        }
        if(ACTION_PAUSE.equals(action)){
            userPause();return START_STICKY;
        }
        if(ACTION_TOGGLE.equals(action)){
            if(isPlaying())userPause();else userResume();
            return START_STICKY;
        }
        if(ACTION_RESUME.equals(action)){
            userResume();return START_STICKY;
        }
        if(ACTION_PLAY.equals(action)){
            String url=intent.getStringExtra(EXTRA_URL);
            if(!PlaybackSource.supported(url)){
                abortForegroundExit("재생할 수 없는 주소예요");
                return START_NOT_STICKY;
            }
            boolean handoff=intent.getBooleanExtra(EXTRA_SAVED,false);
            SavedPlaybackRecovery.Result transferred=handoff?pendingRecovery:null;
            if(handoff)pendingRecovery=null;
            String title=intent.getStringExtra(EXTRA_TITLE);
            boolean isLive=intent.getBooleanExtra(EXTRA_LIVE,false);
            String resumeKey=intent.getStringExtra(EXTRA_RESUME_KEY);
            if(url.equals(currentUrl)&&media!=null&&mediaToken!=null){
                if(transferred!=null&&ownedRecovery!=transferred){
                    if(ownedRecovery!=null)ownedRecovery.deleteTemporary();
                    ownedRecovery=transferred;
                }
                if(handoff){resumePosition=Math.max(0,intent.getIntExtra(EXTRA_POSITION,0));
                    seek(resumePosition);userResume();}
                // Returning from PiP, settings or home must not restart the stream.
                PersistentVideoSurface view=currentView.get();
                if(view!=null&&view.hasSurface())attach(view.getHolder());
                dispatchState();
                ForegroundServiceNotifications.promote(this, NOTIFY_ID, notification(),
                    ForegroundServiceNotifications.TYPE_MEDIA_PLAYBACK);
                return START_STICKY;
            }
            SharedPreferences snapshot=getSharedPreferences(PREFS,MODE_PRIVATE);
            int lastPosition=(!isLive && url.equals(snapshot.getString("url",null))
                 &&snapshot.getBoolean("active",false))?snapshot.getInt("position",0):0;
            if(handoff)lastPosition=intent.getIntExtra(EXTRA_POSITION,lastPosition);
            if(!isLive&&!handoff&&resumeKey!=null&&!resumeKey.isEmpty()){
                int saved=SermonPlaybackResume.read(this,resumeKey);
                if(saved>lastPosition)lastPosition=saved;
            }
            if(ownedRecovery!=null&&ownedRecovery!=transferred){
                releaseMedia("replace recovery file");ownedRecovery.deleteTemporary();ownedRecovery=null;
            }
            ownedRecovery=transferred;
            open(url,title,isLive,lastPosition,resumeKey);
            return START_STICKY;
        }
        if(intent==null){
            SharedPreferences old=getSharedPreferences(PREFS,MODE_PRIVATE);
            String recover=old.getString("url",null);
            if(old.getBoolean("active",false)&&PlaybackSource.supported(recover)){
                open(recover,old.getString("title","연세중앙교회 영상"),
                    old.getBoolean("live",false),old.getInt("position",0),null);
                return START_STICKY;
            }
        }
        return START_NOT_STICKY;
    }

    private void open(String url,String title,boolean isLive,int position,String resumeKey){
        main.removeCallbacks(heartbeat);
        cancelListenAdvance();
        currentUrl=url;
        AppLog.i(TAG,"SESSION_START one service-owned ExoPlayer, live="+isLive+" resumeMs="+position);
        sermonResumeKey=isLive||resumeKey==null||resumeKey.isEmpty()?null:resumeKey;
        currentTitle=(title!=null&&!title.isEmpty())?title:"연세중앙교회 영상";
        if(mediaSession!=null)mediaSession.setMetadata(new MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE,currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST,"연세중앙교회").build());
        live=isLive;
        listeningMode=false;
        manuallyPaused=false;
        ready=false;
        retries=0;
        prepareFailureRetries=0;
        forceHls=false;
        resumePosition=Math.max(0,position);
        // A new MediaPlayer always started at 1x; keep that for every newly opened video.
        if(media!=null){
            try{media.setPlaybackParameters(PlaybackParameters.DEFAULT);}catch(Exception ignored){}
        }
        savePlaybackSnapshot();
        ForegroundServiceNotifications.promote(this, NOTIFY_ID, notification(),
            ForegroundServiceNotifications.TYPE_MEDIA_PLAYBACK);
        prepareMedia("new URL/open");
    }

    private ExoPlayer ensurePlayer(){
        if(media!=null)return media;
        DefaultHttpDataSource.Factory http=new DefaultHttpDataSource.Factory()
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(15000)
            .setReadTimeoutMs(20000);
        DefaultDataSource.Factory data=new DefaultDataSource.Factory(this,http);
        ExoPlayer player=new ExoPlayer.Builder(this)
            .setMediaSourceFactory(new DefaultMediaSourceFactory(data))
            // Same as the old MediaPlayer: no audio-focus request (HomeLivePreview
            // manages its own focus and pauses this session explicitly).
            .setAudioAttributes(new AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(),false)
            .setHandleAudioBecomingNoisy(false)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build();
        player.addListener(new Player.Listener(){
            @Override public void onPlaybackStateChanged(int state){
                if(media!=player)return;
                onState(player,state);
            }
            @Override public void onPlayerError(PlaybackException error){
                if(media!=player)return;
                onError(player,error);
            }
            @Override public void onRenderedFirstFrame(){
                if(media!=player)return;
                if(!videoRendered)playerLog("VIDEO_FIRST_FRAME");
                videoRendered=true;
            }
            @Override public void onVideoSizeChanged(VideoSize size){
                if(media!=player)return;
                playerLog("VIDEO_SIZE "+size.width+"x"+size.height);
            }
            @Override public void onIsPlayingChanged(boolean playing){
                if(media!=player)return;
                updateCache();
                AppLog.i("LogosboxPlayer","IS_PLAYING="+playing+ctx());
            }
            @Override public void onPlayWhenReadyChanged(boolean playWhenReady,int reason){
                if(media!=player)return;
                AppLog.i("LogosboxPlayer","PLAY_WHEN_READY="+playWhenReady+" reason="+playWhenReadyName(reason)+ctx());
            }
            @Override public void onPlaybackSuppressionReasonChanged(int reason){
                if(media!=player)return;
                AppLog.i("LogosboxPlayer","PLAYBACK_SUPPRESSION reason="+reason+ctx());
            }
            @Override public void onPositionDiscontinuity(Player.PositionInfo oldPosition,
                    Player.PositionInfo newPosition,int reason){
                if(media!=player)return;
                long now=SystemClock.elapsedRealtime();
                if(now-lastDiscontinuityMs<200)return;
                lastDiscontinuityMs=now;
                AppLog.i("LogosboxPlayer","POSITION_DISCONTINUITY reason="+discontinuityName(reason)
                    +" old="+oldPosition.positionMs+"ms new="+newPosition.positionMs+"ms live="+live);
            }
        });
        player.addAnalyticsListener(new AnalyticsListener(){
            @Override public void onAudioUnderrun(AnalyticsListener.EventTime time,int bufferSize,
                    long bufferSizeMs,long elapsedSinceLastFeedMs){
                long now=SystemClock.elapsedRealtime();
                if(now-lastUnderrunLogMs<2000)return;
                lastUnderrunLogMs=now;
                AppLog.w("LogosboxPlayer","AUDIO_UNDERRUN bufferMs="+bufferSizeMs+" sinceLastFeedMs="
                    +elapsedSinceLastFeedMs+" live="+live);
            }
            @Override public void onAudioSinkError(AnalyticsListener.EventTime time,Exception error){
                AppLog.e("LogosboxPlayer","AUDIO_SINK_ERROR live="+live,error);
            }
            @Override public void onAudioCodecError(AnalyticsListener.EventTime time,Exception error){
                AppLog.e("LogosboxPlayer","AUDIO_CODEC_ERROR live="+live,error);
            }
        });
        media=player;
        playerSerial++;
        AppLog.i(TAG,"PLAYER_CREATE media3 ExoPlayer player#"+playerSerial+" live="+live);
        if(surface!=null){
            try{player.setVideoSurfaceHolder(surface);playerLog("SURFACE_SET on create");}
            catch(Exception error){AppLog.w("LogosboxPlayer","SURFACE_SET failed",error);}
        }
        return player;
    }

    private static boolean looksLikeHls(String url){
        String lower=url.toLowerCase(Locale.US);
        int query=lower.indexOf('?');
        String path=query>=0?lower.substring(0,query):lower;
        return path.contains(".m3u8")||lower.contains("m3u8");
    }

    /** (Re)loads the current URL into the single player. Never called for surface changes. */
    private void prepareMedia(String reason){
        if(destroyed || currentUrl==null)return;
        ready=false;
        videoRendered=false;
        completionHandled=false;
        final Object token=new Object();
        mediaToken=token;
        try{
            ExoPlayer player=ensurePlayer();
            MediaItem.Builder item=new MediaItem.Builder().setUri(Uri.parse(currentUrl));
            boolean hls=forceHls||looksLikeHls(currentUrl)||(live&&!PlaybackSource.isSaved(currentUrl));
            if(hls)item.setMimeType(MimeTypes.APPLICATION_M3U8);
            AppLog.i(TAG,"SESSION_PREPARE reason="+reason+" hls="+hls+" retry="+retries
                +" failRetry="+prepareFailureRetries+ctx());
            if(!live&&resumePosition>0)player.setMediaItem(item.build(),resumePosition);
            else player.setMediaItem(item.build(),true);
            player.setPlayWhenReady(!manuallyPaused);
            player.prepare();
            refreshNotification();
        }catch(Exception error){
            ready=false;
            AppLog.e(TAG,"SESSION_PREPARE failed",error);
            dispatchError(token,-1,-1);
            if(++prepareFailureRetries<=UiPolling.MAX_PREPARE_FAILURE_RETRIES){
                main.postDelayed(()->{
                    if(!destroyed&&currentUrl!=null&&!manuallyPaused)
                        prepareMedia("prepare-failure retry "+prepareFailureRetries);
                },5500);
            }else{
                manuallyPaused=true;
                refreshNotification();
            }
        }
    }

    private void onState(ExoPlayer player,int state){
        updateCache();
        AppLog.i("LogosboxPlayer","PLAYBACK_STATE="+stateName(state)+ctx());
        if(state==Player.STATE_BUFFERING&&ready&&rebufferStartMs==0){
            rebufferStartMs=SystemClock.elapsedRealtime();
            AppLog.w("LogosboxPlayer","REBUFFER_START"+ctx());
        }else if(state!=Player.STATE_BUFFERING&&rebufferStartMs!=0){
            AppLog.w("LogosboxPlayer","REBUFFER_END durationMs="+(SystemClock.elapsedRealtime()-rebufferStartMs)+ctx());
            rebufferStartMs=0;
        }
        final Object token=mediaToken;
        if(state==Player.STATE_READY&&!ready){
            ready=true;retries=0;prepareFailureRetries=0;
            AppLog.i(TAG,"SESSION_READY player prepared");
            savePlaybackSnapshot();
            refreshNotification();
            dispatchPrepared(token);
            main.removeCallbacks(heartbeat);
            main.postDelayed(heartbeat,6000);
        }else if(state==Player.STATE_ENDED&&!completionHandled){
            completionHandled=true;
            AppLog.i(TAG,"SESSION_ENDED live="+live);
            if(live && !manuallyPaused){
                main.postDelayed(()->{
                    if(!destroyed&&mediaToken==token&&!manuallyPaused)prepareMedia("live restart after end");
                },2500);
            }else{
                manuallyPaused=true;
                try{player.setPlayWhenReady(false);}catch(Exception ignored){}
                completeSermonResume();
                savePlaybackSnapshot();
                refreshNotification();
                dispatchCompletion(token);
                scheduleListenAdvance();
            }
        }
    }

    private void onError(ExoPlayer player,PlaybackException error){
        final Object token=mediaToken;
        if(!live){
            try{resumePosition=Math.max(0,(int)Math.min(Integer.MAX_VALUE,player.getCurrentPosition()));}
            catch(Exception ignored){}
        }
        ready=false;
        updateCache();
        AppLog.w(TAG,"SESSION_ERROR "+error.getErrorCodeName()+" ("+error.errorCode+"); retry="
            +retries+" userPaused="+manuallyPaused,error);
        dispatchError(token,error.errorCode,0);
        if(!forceHls&&!looksLikeHls(currentUrl)&&!PlaybackSource.isSaved(currentUrl)&&
                error.errorCode==PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED){
            // MediaPlayer sniffed HLS without an .m3u8 extension; ExoPlayer needs the type.
            forceHls=true;
            AppLog.i(TAG,"SESSION_RETRY as HLS");
            prepareMedia("HLS fallback");
            return;
        }
        // Do not silently abandon a live stream on a transient error.
        if(!manuallyPaused && currentUrl!=null && retries<UiPolling.MAX_PLAYBACK_ERROR_RETRIES){
            retries++;
            int delay=live&&error.errorCode==PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW?0:
                Math.min(30000,2500*Math.min(retries,12));
            main.postDelayed(()->{
                if(!destroyed&&mediaToken==token&&!manuallyPaused&&currentUrl!=null&&retries<=UiPolling.MAX_PLAYBACK_ERROR_RETRIES)
                    prepareMedia(error.errorCode==PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW?
                        "BEHIND_LIVE_WINDOW retry "+retries:"error retry "+retries);
            },delay);
        }else if(!manuallyPaused){
            manuallyPaused=true;
            refreshNotification();
        }
    }

    private boolean onMainThread(){return Looper.myLooper()==Looper.getMainLooper();}

    private void updateCache(){
        if(!onMainThread())return;
        cachedPlaying=computePlaying();
        cachedPosition=computePosition();
        cachedDuration=computeDuration();
    }

    public void attach(SurfaceHolder newSurface){
        if(destroyed)return;
        if(!onMainThread()){main.post(()->attach(newSurface));return;}
        if(surface==newSurface){
            playerLog("SURFACE_ATTACH_NOOP same="+(newSurface!=null));
            return;
        }
        SurfaceHolder previous=surface;
        surface=newSurface;
        if(media!=null){
            try{
                if(newSurface==null){
                    media.clearVideoSurface();
                    traceInstance("SURFACE_CLEAR","attach(null) hadPrevious="+(previous!=null));
                }else{
                    media.setVideoSurfaceHolder(newSurface);
                    PersistentVideoSurface cur=currentView.get();
                    traceInstance("SURFACE_SET","owner="+surfaceOwner+" isCurrentView="
                        +(cur!=null&&cur.getHolder()==newSurface)+" hadPrevious="+(previous!=null));
                }
            }catch(Exception error){
                AppLog.w("LogosboxPlayer","SURFACE_ATTACH_FAIL",error);
            }
        }
    }
    /** Called synchronously from surfaceDestroyed/detach when no replacement view exists. */
    void detachSurface(SurfaceHolder lost){
        if(destroyed||lost==null||surface!=lost)return;
        surface=null;
        if(media!=null){
            try{media.clearVideoSurfaceHolder(lost);}
            catch(Exception error){AppLog.w("LogosboxPlayer","SURFACE_CLEAR failed",error);}
        }
        traceInstance("SURFACE_CLEAR","owner="+surfaceOwner+" detach-lost-holder");
    }
    private static void playerLog(String message){
        AppLog.i("LogosboxPlayer",message);
    }
    public void userPause(){
        if(!onMainThread()){main.post(this::userPause);return;}
        playerLog("USER_PAUSE"+ctx());
        manuallyPaused=true;
        if(media!=null){
            try{media.setPlayWhenReady(false);}catch(Exception ignored){}
        }
        updateCache();
        savePlaybackSnapshot();
        refreshNotification();
        dispatchState();
    }
    public void userResume(){
        if(!onMainThread()){main.post(this::userResume);return;}
        playerLog("USER_RESUME prepared="+ready+ctx());
        cancelListenAdvance();
        manuallyPaused=false;
        int state=media==null?Player.STATE_IDLE:media.getPlaybackState();
        if(media!=null&&ready&&state==Player.STATE_ENDED&&!live){
            // MediaPlayer.start() after completion restarted from the beginning.
            try{completionHandled=false;media.seekTo(0);media.setPlayWhenReady(true);}catch(Exception ignored){}
        }else if(media!=null&&mediaToken!=null&&(state==Player.STATE_READY||state==Player.STATE_BUFFERING)){
            try{media.setPlayWhenReady(true);}catch(Exception ignored){}
        }else if(currentUrl!=null)prepareMedia("user resume without ready player");
        updateCache();
        savePlaybackSnapshot();
        refreshNotification();
        dispatchState();
    }
    public void seek(int ms){
        if(!onMainThread()){main.post(()->seek(ms));return;}
        if(!live && ready && media!=null){
            cancelListenAdvance();
            try{completionHandled=false;media.seekTo(Math.max(0,ms));}catch(Exception ignored){}
            updateCache();
            savePlaybackSnapshot();
        }
    }
    public boolean isPlaying(){
        if(!onMainThread())return cachedPlaying;
        return cachedPlaying=computePlaying();
    }
    private boolean computePlaying(){
        try{
            if(!ready||media==null||!media.getPlayWhenReady())return false;
            int state=media.getPlaybackState();
            return state==Player.STATE_READY||state==Player.STATE_BUFFERING;
        }catch(Exception ignored){return false;}
    }
    public boolean isPrepared(){return ready;}
    boolean isCurrentSource(String url){return url.equals(currentUrl);}
    boolean hasRenderedVideo(){return videoRendered;}
    String sessionTitle(){return currentTitle;}
    public boolean isPausedByUser(){return manuallyPaused;}
    public int getPosition(){
        if(!onMainThread())return cachedPosition;
        return cachedPosition=computePosition();
    }
    private int computePosition(){
        try{return ready&&media!=null?(int)Math.max(0,Math.min(Integer.MAX_VALUE,media.getCurrentPosition())):resumePosition;}
        catch(Exception ignored){return 0;}
    }
    public int getDuration(){
        if(!onMainThread())return cachedDuration;
        return cachedDuration=computeDuration();
    }
    private int computeDuration(){
        try{
            if(!ready||media==null||live)return 0;
            long duration=media.getDuration();
            return duration==C.TIME_UNSET?0:(int)Math.max(0,Math.min(Integer.MAX_VALUE,duration));
        }catch(Exception ignored){return 0;}
    }
    public int getVideoWidth(){
        try{
            if(media==null||!onMainThread())return 0;
            VideoSize size=media.getVideoSize();
            return Math.round(size.width*(size.pixelWidthHeightRatio>0?size.pixelWidthHeightRatio:1f));
        }catch(Exception ignored){return 0;}
    }
    public int getVideoHeight(){
        try{return media==null||!onMainThread()?0:media.getVideoSize().height;}
        catch(Exception ignored){return 0;}
    }
    public int getAudioSessionId(){
        try{return media==null||!onMainThread()?0:media.getAudioSessionId();}
        catch(Exception ignored){return 0;}
    }
    public float getSpeed(){
        try{return media==null||!onMainThread()?1f:media.getPlaybackParameters().speed;}
        catch(Exception ignored){return 1f;}
    }
    /** Playback speed for VOD only (FullscreenPlayer speed menu). */
    public boolean setSpeed(float speed){
        if(live||media==null||!onMainThread()||speed<=0f)return false;
        try{media.setPlaybackParameters(new PlaybackParameters(speed));AppLog.i(TAG,"SPEED "+speed+ctx());return true;}
        catch(Exception ignored){return false;}
    }
    public int getBufferPercentage(){return 0;}
    public boolean isLive(){return live;}
    public boolean isListeningMode(){return listeningMode;}
    public void setListeningMode(boolean value){
        if(listeningMode==value)return;
        listeningMode=value;
        traceInstance(value?"LISTEN_ENTER":"LISTEN_EXIT","setListeningMode");
        if(!value)cancelListenAdvance();
        refreshNotification();
    }
    /** Player Intent of the item now playing in listening mode (null outside listening mode). */
    public void setListenQueue(Intent current){
        listenQueue=current;
        if(current==null)cancelListenAdvance();
    }
    public Intent pendingListenNext(){return listenAdvanceAt>0?pendingListenNext:null;}
    public long listenAdvanceDeadline(){return listenAdvanceAt;}
    public void cancelListenAdvance(){
        main.removeCallbacks(listenAdvance);
        if(listenAdvanceAt>0)traceInstance("LISTEN_NEXT_CANCEL","cancelListenAdvance");
        listenAdvanceAt=0;
        pendingListenNext=null;
    }
    private void scheduleListenAdvance(){
        cancelListenAdvance();
        if(!listeningMode||live||listenQueue==null||currentUrl==null)return;
        if(!AppSettings.enabled(this,AppSettings.BACKGROUND_AUDIO))return;
        Intent next=MobilePlayerActivity.nextReplayFor(this,listenQueue,currentUrl);
        if(next==null){traceInstance("LISTEN_NEXT_NONE","end of list");return;}
        pendingListenNext=next;
        listenAdvanceAt=SystemClock.elapsedRealtime()+ReplayAutoplay.DELAY_MS;
        main.postDelayed(listenAdvance,ReplayAutoplay.DELAY_MS);
        traceInstance("LISTEN_NEXT_SCHEDULED","delayMs="+ReplayAutoplay.DELAY_MS);
    }
    private void advanceListening(){
        Intent next=pendingListenNext;
        listenAdvanceAt=0;
        pendingListenNext=null;
        if(next==null||destroyed||!listeningMode)return;
        String[] source=MobilePlayerActivity.replaySource(next);
        if(source==null){traceInstance("LISTEN_NEXT_SKIP","unplayable next");return;}
        int position=source[2].isEmpty()?0:Math.max(0,SermonPlaybackResume.read(this,source[2]));
        traceInstance("LISTEN_NEXT_START","resumeMs="+position);
        listenQueue=next;
        open(source[0],source[1],false,position,source[2]);
        // open() starts every new item in video mode; this one continues as sound only.
        listeningMode=true;
        attach(null);
        refreshNotification();
        MobilePlayerActivity.listeningAdvanced(next);
    }
    private void listenFromPip(){
        if(currentUrl==null)return;
        if(!AppSettings.enabled(this,AppSettings.BACKGROUND_AUDIO)){
            Toast.makeText(this,"설정에서 화면 꺼짐 음성 재생을 켜 주세요",Toast.LENGTH_SHORT).show();
            return;
        }
        // Finishing the PiP activity may remove its task. Do not interpret
        // that one transition as the user deliberately stopping playback.
        pipListeningExitInProgress=true;
        main.postDelayed(()->pipListeningExitInProgress=false,5000);
        AppLog.i(TAG,"PIP_LISTEN preserving playback");
        setListeningMode(true);
        attach(null);
        MobilePlayerActivity.listenFromPip();
        MobileHomeActivity.listenFromPip();
    }
    private void recordFromNotification(boolean audio){
        RecordingShortcutPolicy.Decision decision=RecordingShortcutPolicy.decide(
            audio,RecordingService.activeNow,RecordingService.recordingAudioNow,
            RecordingService.finishingNow,currentUrl,
            AppSettings.enabled(this,audio?AppSettings.AUDIO_RECORD:AppSettings.VIDEO_RECORD),
            AppSettings.wifiAllowed(this));
        Log.i(TAG,"NOTIFICATION_RECORD audio="+audio+" decision="+decision);
        if(decision==RecordingShortcutPolicy.Decision.START_AUDIO ||
                decision==RecordingShortcutPolicy.Decision.START_VIDEO){
            Intent start=new Intent(this,RecordingService.class)
                .setAction(RecordingService.ACTION_START)
                .putExtra(RecordingService.EXTRA_URL,currentUrl)
                .putExtra(RecordingService.EXTRA_IS_LIVE,live)
                .putExtra(RecordingService.EXTRA_MODE,audio?RecordingService.MODE_AUDIO:"video");
            if(!ForegroundServiceStarts.launch(this,start)){
                AppLog.e(TAG,"Recording start from notification denied");
                Toast.makeText(this,"녹화·녹음을 시작하지 못했어요. 앱에서 다시 시도해 주세요",Toast.LENGTH_LONG).show();
            }
        }else if(decision==RecordingShortcutPolicy.Decision.STOP){
            try{startService(new Intent(this,RecordingService.class).setAction(RecordingService.ACTION_STOP));}
            catch(Exception error){
                AppLog.e(TAG,"Recording stop from notification failed",error);
                Toast.makeText(this,"녹화·녹음 중지를 요청하지 못했어요",Toast.LENGTH_LONG).show();
            }
        }else{
            String message=decision==RecordingShortcutPolicy.Decision.BUSY?
                "진행 중인 녹화·녹음을 먼저 중지해 주세요":
                decision==RecordingShortcutPolicy.Decision.SAVING?"이전 녹화 파일을 저장하고 있어요":
                decision==RecordingShortcutPolicy.Decision.DISABLED?"설정에서 해당 녹화·녹음 기능을 켜 주세요":
                decision==RecordingShortcutPolicy.Decision.WIFI_REQUIRED?"Wi-Fi 전용 녹화 설정을 확인해 주세요":
                "현재 영상은 녹화·녹음을 지원하지 않아요";
            Toast.makeText(this,message,Toast.LENGTH_SHORT).show();
        }
    }
    /** Identity of the current load (changes on every new load/retry), or null. */
    public Object getMedia(){return media==null?null:mediaToken;}
    public String getTitle(){return currentTitle;}

    private void dispatchState(){
        PersistentVideoSurface view=currentView.get();
        if(view!=null)view.onSessionChanged(this);
    }
    private void dispatchPrepared(Object m){
        PersistentVideoSurface view=currentView.get();
        if(view!=null)view.onSessionReady(m);
    }
    private void dispatchError(Object m,int what,int extra){
        PersistentVideoSurface view=currentView.get();
        if(view!=null)view.onSessionError(m,what,extra);
    }
    private void dispatchCompletion(Object m){
        PersistentVideoSurface view=currentView.get();
        if(view!=null)view.onSessionComplete(m);
    }
    private void savePlaybackSnapshot(){
        if(currentUrl==null)return;
        persistSermonResume();
        getSharedPreferences(PREFS,MODE_PRIVATE).edit()
            .putString("url",currentUrl)
            .putString("title",currentTitle)
            .putBoolean("live",live)
            .putInt("position",live?0:getPosition())
            .putBoolean("active",!manuallyPaused)
            .apply();
    }
    private PendingIntent playerIntent(){
        Intent intent=new Intent(this,MobilePlayerActivity.class);
        intent.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_SINGLE_TOP|
            Intent.FLAG_ACTIVITY_CLEAR_TOP);
        intent.putExtra(PlaybackSource.isSaved(currentUrl)?"savedVideoUrl":live?"liveUrl":"bannerUrl",currentUrl);
        intent.putExtra("session_title",currentTitle);
        intent=FlutterNotificationRoute.open(this,"player",intent);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        return PendingIntent.getActivity(this,951,intent,flags);
    }
    private void updateMediaSession(){
        if(mediaSession==null)return;
        int state=manuallyPaused?PlaybackState.STATE_PAUSED:
            (ready?PlaybackState.STATE_PLAYING:PlaybackState.STATE_BUFFERING);
        long pos=live?PlaybackState.PLAYBACK_POSITION_UNKNOWN:getPosition();
        long options=PlaybackState.ACTION_PLAY|PlaybackState.ACTION_PAUSE|
                PlaybackState.ACTION_PLAY_PAUSE|PlaybackState.ACTION_STOP;
        if(!live)options|=PlaybackState.ACTION_SEEK_TO;
        PlaybackState.Builder stateBuilder=new PlaybackState.Builder()
            .setActions(options)
            .setState(state,pos,manuallyPaused?0f:1f);
        if(showRecordingActions()){
            stateBuilder.addCustomAction(ACTION_RECORD_VIDEO,recordLabel(false),recordIcon(false));
            stateBuilder.addCustomAction(ACTION_RECORD_AUDIO,recordLabel(true),recordIcon(true));
        }
        mediaSession.setPlaybackState(stateBuilder.build());
    }
    private boolean showRecordingActions(){
        return RecordingShortcutPolicy.supports(currentUrl) || RecordingService.activeNow || RecordingService.finishingNow;
    }
    private String recordLabel(boolean audio){
        if(RecordingService.finishingNow&&RecordingService.recordingAudioNow==audio)
            return audio?"녹음 저장 중":"녹화 저장 중";
        if(RecordingService.activeNow && RecordingService.recordingAudioNow==audio)
            return audio?"녹음 중지":"녹화 중지";
        return audio?"음성 녹음":"영상 녹화";
    }
    private int recordIcon(boolean audio){
        String name=audio?"logos_record_audio":"logos_record_video";
        int id=getResources().getIdentifier(name,"drawable",getPackageName());
        return id!=0?id:(audio?android.R.drawable.ic_btn_speak_now:android.R.drawable.presence_video_online);
    }
    private PendingIntent control(String action,int request){
        Intent command=new Intent(this,PlaybackSessionService.class);
        command.setAction(action);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        return PendingIntent.getService(this,request,command,flags);
    }
    private Notification notification(){
        updateMediaSession();
        Notification.Builder b=Build.VERSION.SDK_INT>=26?
            new Notification.Builder(this,CHANNEL):new Notification.Builder(this);
        b.setSmallIcon(android.R.drawable.ic_media_play)
         .setContentTitle(currentTitle)
         .setContentText(manuallyPaused?"일시정지됨 · 눌러 재생 화면 열기":
                          (listeningMode?"듣기 모드 · 화면 잠금 중에도 재생":
                           "영상 재생 중 · 눌러 재생 화면 열기"))
         .setOngoing(!manuallyPaused)
         .setOnlyAlertOnce(true)
         .setGroup("church_active_media_playback")
         .setCategory(Notification.CATEGORY_TRANSPORT)
         .setContentIntent(playerIntent());
        if(mediaSession!=null){
            mediaSession.setSessionActivity(playerIntent());
            if(Build.VERSION.SDK_INT>=21)
                b.setStyle(new Notification.MediaStyle().setMediaSession(mediaSession.getSessionToken())
                    .setShowActionsInCompactView(showRecordingActions()?new int[]{0,1,2}:new int[]{0,1}));
        }
        if(manuallyPaused)
            b.addAction(android.R.drawable.ic_media_play,"계속 재생",control(ACTION_RESUME,953));
        else
            b.addAction(android.R.drawable.ic_media_pause,"일시정지",control(ACTION_PAUSE,953));
        if(showRecordingActions()){
            b.addAction(recordIcon(false),recordLabel(false),control(ACTION_RECORD_VIDEO,954));
            b.addAction(recordIcon(true),recordLabel(true),control(ACTION_RECORD_AUDIO,955));
        }
        Intent stop=new Intent(this,PlaybackSessionService.class);
        stop.setAction(ACTION_STOP);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        PendingIntent stopAction=PendingIntent.getService(this,952,stop,flags);
        b.addAction(android.R.drawable.ic_menu_close_clear_cancel,"영상 종료",stopAction);
        return b.build();
    }
    private void refreshNotification(){
        if(currentUrl==null)return;
        NotificationManager manager=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
        manager.notify(NOTIFY_ID,notification());
    }
    private Notification placeholderNotification(String text){
        Notification.Builder b=Build.VERSION.SDK_INT>=26?
            new Notification.Builder(this,CHANNEL):new Notification.Builder(this);
        return b.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(currentTitle)
            .setContentText(text==null||text.isEmpty()?"연세중앙교회 영상":text)
            .setOngoing(false).setOnlyAlertOnce(true).build();
    }
    private void abortForegroundExit(String text){
        try{
            ForegroundServiceNotifications.promote(this, NOTIFY_ID, placeholderNotification(text),
                ForegroundServiceNotifications.TYPE_MEDIA_PLAYBACK);
            if(Build.VERSION.SDK_INT>=24)stopForeground(STOP_FOREGROUND_REMOVE);
            else stopForeground(true);
        }catch(Exception ignored){}
        stopSelf();
    }
    private void persistSermonResume(){
        if(live||sermonResumeKey==null)return;
        SermonPlaybackResume.save(this,sermonResumeKey,getPosition(),getDuration());
    }
    /** Natural end: apply 15s rules so near-end positions clear stored resume. */
    private void completeSermonResume(){
        if(live||sermonResumeKey==null)return;
        int duration=getDuration();
        int position=getPosition();
        if(duration>0)position=Math.max(position,duration);
        SermonPlaybackResume.save(this,sermonResumeKey,position,duration);
    }
    private void stopByUser(){
        AppLog.i(TAG,"USER_STOP pressed"+ctx());
        cancelListenAdvance();
        listenQueue=null;
        persistSermonResume();
        sermonResumeKey=null;
        getSharedPreferences(PREFS,MODE_PRIVATE).edit().putBoolean("active",false).remove("url").apply();
        main.removeCallbacksAndMessages(null);
        releaseMedia("user stop");
        if(ownedRecovery!=null){ownedRecovery.deleteTemporary();ownedRecovery=null;}
        currentUrl=null;
        listeningMode=false;
        manuallyPaused=true;
        ready=false;
        dispatchState();
        stopForeground(true);
        stopSelf();
    }
    private void releaseMedia(String reason){
        ExoPlayer player=media;
        if(player!=null)AppLog.i(TAG,"PLAYER_RELEASE reason="+reason+ctx());
        media=null;
        mediaToken=null;
        if(player!=null){
            try{player.release();}catch(Exception ignored){}
        }
        ready=false;
        cachedPlaying=false;
    }
    @Override public void onTaskRemoved(Intent rootIntent){
        // Recents swipe is an explicit exit, unlike Home or screen lock.
        // RecordingService is independent and must keep saving recordings.
        if(pipListeningExitInProgress && listeningMode){
            pipListeningExitInProgress=false;
            Log.i(TAG,"PIP_LISTEN task removed; keeping audio");
            super.onTaskRemoved(rootIntent);
            return;
        }
        stopByUser();
        super.onTaskRemoved(rootIntent);
    }
    @Override public void onDestroy(){
        destroyed=true;
        if(active==this)active=null;
        main.removeCallbacksAndMessages(null);
        releaseMedia("service destroyed");
        if(mediaSession!=null){
            try{mediaSession.setActive(false);mediaSession.release();}
            catch(Exception ignored){}
            mediaSession=null;
        }
        super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}
