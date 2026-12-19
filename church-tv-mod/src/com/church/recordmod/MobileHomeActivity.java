package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.PendingIntent;
import android.app.PictureInPictureParams;
import android.app.RemoteAction;
import android.content.BroadcastReceiver;
import android.content.IntentFilter;
import android.content.res.Configuration;
import android.graphics.Rect;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.util.TypedValue;
import android.util.Rational;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Typeface;
import android.net.ConnectivityManager;
import android.net.NetworkInfo;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.InputMethodManager;
import android.content.Context;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import android.graphics.drawable.GradientDrawable;
import android.util.LruCache;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.InputStream;
import java.io.Serializable;
import java.lang.reflect.Field;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Touch-first portrait home and live navigation, backed by the official APIs
 * used by the stock Yonsei Church TV app.
 * The original TV screen and original PlaybackActivity remain available.
 */
public final class MobileHomeActivity extends Activity {
    private boolean renderedDark;
    private final Handler handler=new Handler(Looper.getMainLooper());
    private final HomeVideoCards videoCards=new HomeVideoCards(this);
    private final ExecutorService workers=Executors.newFixedThreadPool(3);
    private final ExecutorService savedLookup=Executors.newSingleThreadExecutor();
    private final PosterImages posters=new PosterImages(this);
    private LinearLayout page;
    private LinearLayout tabs;
    private LinearLayout bottomTabs;
    private FrameLayout contentStage;
    FrameLayout stage(){return contentStage;}
    boolean pipHidden(){return inMiniPip;}
    private LinearLayout appFrame,appHeader;
    private FrameLayout subHeaderSlot;
    private String subHeaderTitle;
    private FrameLayout wideRoot;
    private View navDivider;
    private MiniPlaybackBar miniPlayer;
    private boolean inMiniPip,miniPipExitPending,internalNavigation,keepAudioFromPip;
    private boolean firstScene=true;
    private int transitionTicket;
    private static volatile java.lang.ref.WeakReference<MobileHomeActivity> visibleHome=
        new java.lang.ref.WeakReference<MobileHomeActivity>(null);
    /** Used by the legacy splash guard. A paused Home is still a valid
     * application destination behind Settings, Library, or the player.
     */
    public static boolean hasActiveHome(){
        MobileHomeActivity home=visibleHome.get();
        return home!=null&&!home.isFinishing()&&
            (android.os.Build.VERSION.SDK_INT<17||!home.isDestroyed());
    }
    private LinearLayout contentTarget;
    private HorizontalScrollView categoryScroll;
    private ScrollView scroll;
    private String current="home";
    private RecordingLibraryScreen libraryScreen;
    private Bundle libraryState;
    private String libraryBack="home";
    private String currentKey="";
    private String selectedCategoryTitle;
    private int currentPage=1;
    private volatile int generation=0;
    EditText homeSearchField;
    private boolean imeKeyboardVisible;
    private Button homeEdit;
    private TextView appTitle;
    private android.widget.ImageView appLogo;
    private View headerSpace;
    private boolean homeContentReady;
    private ScrollView cachedHomeScroll;
    private LinearLayout cachedHomePage;
    private int cachedHomeScrollY;
    private Button addHomeCard;
    private View homeSettings,homeRefresh;
    private TextView homeTitle;
    private final SermonBrowser sermons=new SermonBrowser(this);
    private final YbsBrowser ybs=new YbsBrowser(this);
    final HomeVideoSearch videoSearch=new HomeVideoSearch(this);
    final CategoryBrowser categories=new CategoryBrowser(this);
    final LiveScreen live=new LiveScreen(this);
    private final HomeBoard board=new HomeBoard(this);
    private final Runnable sermonCatalogPoll=new Runnable(){
        @Override public void run(){
            if(!foreground)return;
            sermons.tick();
            handler.postDelayed(this,UiPolling.SERMON_CATALOG_MS);
        }
    };
    private String browseBack="more";
    private long lastHomeBackAt=0L;
    private boolean foreground=false;
    private final Runnable miniPlayerPoll=new Runnable(){
        @Override public void run(){
            if(!foreground)return;
            if(miniPlayer!=null){
                miniPlayer.refresh();refreshMiniPipParams();
            }
            handler.postDelayed(this,UiPolling.MINI_PLAYER_MS);
        }
    };
    private final Runnable recordingStatusPoll=new Runnable(){
        @Override public void run(){
            if(!foreground||!"home".equals(current))return;
            board.paintRecording();
            refreshDownloadButtons();
            refreshResumeChips();
            handler.postDelayed(this,UiPolling.RECORDING_STATUS_MS);
        }
    };
    private String userId="";
    boolean homeNeedsReconnect;
    private boolean homeNetworkRegistered;
    private final BroadcastReceiver homeNetworkChange=new BroadcastReceiver(){
        @Override public void onReceive(Context context,Intent intent){ refreshHomeOnReconnect(); }
    };

    @Override public void onCreate(Bundle state){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(state);
        if(CoverDisplayRouting.redirectIfNeeded(this))return;
        if(RequiredSetup.shouldShow(this)){
            LogosMotion.start(this,new android.content.Intent(this,SetupGuideActivity.class));
            finish();
            return;
        }
        visibleHome=new java.lang.ref.WeakReference<MobileHomeActivity>(this);
        AppleStyle.window(this);
        if(Build.VERSION.SDK_INT>=31){
            int splashBg=SplashAppearance.background(AppleStyle.usesDarkMode(this));
            getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(splashBg));
        }
        AppSettings.base(this);
        userId=getSavedUserId();
        board.prepare();
        initializeCatalog();
        buildFrame();
        String initial=state==null?getIntent().getStringExtra("open_tab"):
            state.getString("theme_home_tab",getIntent().getStringExtra("open_tab"));
        if(state!=null&&"sermons".equals(initial)){
            sermons.restore(state);
            choose("sermons");
        }else if(state!=null&&"search".equals(initial)){
            videoSearch.restore(state.getString("video_query",""),state.getString("video_group",""));
            choose("search");
        }else if(state!=null&&"ybs_search".equals(initial)){
            ybs.showYbsSearch(state.getString("ybs_search_query",""));
        }else if(state!=null&&"ybs_group".equals(initial)){
            ybs.showYbsGroup(state.getString("theme_home_key",""));
        }else if(state!=null&&"ybs_list".equals(initial)){
            ybs.showYbsSection(state.getString("theme_home_key",""),state.getString("ybs_section",""));
        }else if(state!=null&&"category".equals(initial)){
            String key=state.getString("theme_home_key","");
            String name=state.getString("theme_home_category_title",categoryTitle(key));
            if(name!=null)categories.show(name,key,false);
            else choose("home");
        }else if("library".equals(initial)){
            libraryState=state;
            choose("library");
            if(state!=null){
                libraryBack=state.getString("library_back","home");
                currentKey=state.getString("theme_home_key","");
                selectedCategoryTitle=state.getString("theme_home_category_title",categoryTitle(currentKey));
                ybs.restore(state.getString("ybs_section",""),state.getString("ybs_search_query",""));
                browseBack=state.getString("theme_home_parent","more");
            }
        }else if("live".equals(initial)||"more".equals(initial)||"video_menu".equals(initial)||
                 "audio_tools".equals(initial)||isBrowseMode(initial))choose(initial);
        else choose("home");
        if(state!=null&&isBrowseMode(current)){
            browseBack=state.getString("theme_home_parent","more");
            rebuildTabs();
        }
    }
    private void initializeCatalog(){
        sermons.loadCatalog(userId);
    }

    @Override protected void onSaveInstanceState(Bundle out){
        out.putString("theme_home_tab",current);
        out.putString("theme_home_key",currentKey);
        out.putString("theme_home_category_title",selectedCategoryTitle);
        out.putString("theme_home_parent",browseBack);
        ybs.save(out);
        out.putString("video_query",videoSearch.query());
        out.putString("video_group",videoSearch.group());
        sermons.save(out);
        if(libraryScreen!=null){
            libraryScreen.saveState(out);
            out.putString("library_back",libraryBack);
        }
        super.onSaveInstanceState(out);
    }
    @Override public void onConfigurationChanged(Configuration configuration){
        super.onConfigurationChanged(configuration);
        if(FoldableCoverScreen.isCover(configuration.screenWidthDp,configuration.screenHeightDp,
            configuration.smallestScreenWidthDp)){CoverDisplayRouting.redirectIfNeeded(this);return;}
        if(appFrame!=null)FoldableLayout.relayoutShell(this,appFrame);
    }
    static String categoryTitle(String key){
        if("B139".equals(key))return "예배";
        if("B140".equals(key))return "찬양";
        if("B141".equals(key))return "뉴스";
        if("B142".equals(key))return "문화·행사";
        if("B143".equals(key))return "기획·특집";
        if("B144".equals(key))return "어린이";
        if("P000".equals(key))return "기도음악";
        return null;
    }

    /** One Back returns to the parent tab, never exits the app.
     *  A second, deliberate Back within 2.2 seconds from Home backgrounds it.
     */
    @Override public void onBackPressed(){
        if(board.editing()){board.setHomeEditing(false);return;}
        if("ybs_list".equals(current)){ybs.showYbsGroup(currentKey);return;}
        if("ybs_group".equals(current)){choose("ybstv",true);return;}
        if("ybs_search".equals(current)){choose("ybstv",true);return;}
        if("library".equals(current)){choose(libraryBack,true);return;}
        if("video_menu".equals(current)||"audio_tools".equals(current)){choose("more",true);return;}
        if(!"home".equals(current)){
            choose(isBrowseMode(current)?browseBack:"home",true);
            return;
        }
        long now=android.os.SystemClock.elapsedRealtime();
        if(now-lastHomeBackAt>2200L){
            lastHomeBackAt=now;
            Toast.makeText(this,"뒤로 가기를 한 번 더 누르면 앱을 나가요",
                Toast.LENGTH_SHORT).show();
            return;
        }
        lastHomeBackAt=0;
        if(!PlaybackSessionService.hasSession()){
            moveTaskToBack(true);
            return;
        }
        AppleStyle.dialogBuilder(this,"앱을 나갈까요?")
            .setMessage("재생을 계속 들으며 나가거나 재생을 종료할 수 있어요. 진행 중인 녹화는 계속돼요.")
            .setNegativeButton("계속 듣기",(d,w)->moveTaskToBack(true))
            .setNeutralButton("취소",null)
            .setPositiveButton("재생 종료 후 나가기",(d,w)->{
                PlaybackSessionService.command(this,PlaybackSessionService.ACTION_STOP);
                stopService(new Intent(this,BackgroundAudioService.class));
                moveTaskToBack(true);
            }).show();
    }
    static boolean isBrowseMode(String mode){
        return "category".equals(mode)||"worship".equals(mode)||
            "praise".equals(mode)||"prayer".equals(mode)||
            "replay".equals(mode)||"news".equals(mode)||
            "culture".equals(mode)||"special".equals(mode)||
            "kids".equals(mode)||"search".equals(mode)||
            "ybstv".equals(mode)||"ybs_group".equals(mode)||"ybs_list".equals(mode)||
            "ybs_search".equals(mode)||"sermons".equals(mode);
    }
    @Override protected void onNewIntent(Intent intent){
        super.onNewIntent(intent);
        setIntent(intent);
        if(intent!=null){
            String tab=intent.getStringExtra("open_tab");
            if("home".equals(tab)||"live".equals(tab)||"more".equals(tab))
                choose(tab,false,intent.getBooleanExtra(LogosNavigation.EXTRA_BOTTOM_TAB,false));
        }
    }
    @Override public void onResume(){
        super.onResume();
        PlaybackSessionService.trace("HOME_SCREEN_RESUME","cause=lifecycle mode="+current);
        if(AppleStyle.refreshIfChanged(this,renderedDark))return;
        refreshHeaderLogo();
        if(miniPlayer!=null)miniPlayer.resetAfterOpen();
        handler.post(this::refreshResumeChips);
        foreground=true;internalNavigation=false;miniPipExitPending=false;
        if(libraryScreen!=null)libraryScreen.resume();
        AppSettings.applyOrientation(this);
        IntentFilter connection=new IntentFilter(ConnectivityManager.CONNECTIVITY_ACTION);
        if(Build.VERSION.SDK_INT>=33)registerReceiver(homeNetworkChange,connection,Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(homeNetworkChange,connection);
        homeNetworkRegistered=true;
        refreshHomeOnReconnect();
        if("live".equals(current))live.fetchIfWaiting();
        board.resumeHomeLive();
        scheduleRecordingStatus();
        handler.removeCallbacks(miniPlayerPoll);handler.post(miniPlayerPoll);
        handler.removeCallbacks(sermonCatalogPoll);handler.post(sermonCatalogPoll);
        videoSearch.pollTrends();
    }
    private void scheduleRecordingStatus(){
        handler.removeCallbacks(recordingStatusPoll);
        if(foreground&&"home".equals(current))handler.post(recordingStatusPoll);
    }
    @Override public void onPause(){
        PlaybackSessionService.trace("HOME_SCREEN_PAUSE","cause=lifecycle mode="+current);
        board.cancelDrag();
        foreground=false;
        if(libraryScreen!=null)libraryScreen.pause();
        if(homeNetworkRegistered){
            unregisterReceiver(homeNetworkChange);
            homeNetworkRegistered=false;
        }
        board.pauseHomeLive();
        live.stopPolling();
        handler.removeCallbacks(recordingStatusPoll);
        handler.removeCallbacks(miniPlayerPoll);
        handler.removeCallbacks(sermonCatalogPoll);
        videoSearch.stopTrends();
        super.onPause();
    }
    @Override protected void onActivityResult(int request,int result,Intent data){
        super.onActivityResult(request,result,data);
        if(libraryScreen!=null)libraryScreen.activityResult(request,result);
    }
    void dispatchSuperTouch(MotionEvent event){super.dispatchTouchEvent(event);}
    @Override public boolean dispatchTouchEvent(MotionEvent event){
        return board.onTouch(event)||super.dispatchTouchEvent(event);
    }
    boolean hasNetwork(){
        ConnectivityManager connectivity=(ConnectivityManager)getSystemService(CONNECTIVITY_SERVICE);
        NetworkInfo network=connectivity==null?null:connectivity.getActiveNetworkInfo();
        return network!=null&&network.isConnected();
    }
    void refreshHomeOnReconnect(){
        if(!foreground||!"home".equals(current))return;
        if(!hasNetwork()){homeNeedsReconnect=true;return;}
        homeNeedsReconnect=false;
    }
    void invalidateHomeCache(){
        homeContentReady=false;
        cachedHomeScroll=null;
        cachedHomePage=null;
        cachedHomeScrollY=0;
    }
    private void cacheHomeIfLeaving(){
        if(!"home".equals(current)||scroll==null||!homeContentReady)return;
        cachedHomeScrollY=scroll.getScrollY();
        cachedHomePage=page;
        cachedHomeScroll=scroll;
        scroll.animate().cancel();
        if(scroll.getParent()==contentStage)contentStage.removeView(scroll);
    }
    void refreshHomeContent(){
        if(!"home".equals(current))return;
        generation++;
        invalidateHomeCache();
        board.loadHome();
        homeContentReady=true;
        cachedHomeScroll=scroll;
        cachedHomePage=page;
        cachedHomeScrollY=scroll.getScrollY();
        syncSearchHistoryPanels();
    }
    @Override public void onDestroy(){
        if(visibleHome.get()==this)visibleHome.clear();
        board.clearHomeLive();
        generation++;
        workers.shutdownNow();
        savedLookup.shutdownNow();
        posters.shutdown();
        sermons.close();
        videoSearch.closeFeed();
        live.stopPolling();
        handler.removeCallbacks(recordingStatusPoll);
        handler.removeCallbacks(miniPlayerPoll);
        handler.removeCallbacks(sermonCatalogPoll);
        if(miniPlayer!=null)miniPlayer.releaseSurface();
        super.onDestroy();
    }
    /** Temporarily suppress automatic PiP for navigation within Logosbox. */
    void prepareInternalNavigation(){
        internalNavigation=true;
        if(Build.VERSION.SDK_INT>=31)try{setPictureInPictureParams(miniPipParams(false));}
        catch(Exception ignored){}
    }
    void cancelInternalNavigation(){
        internalNavigation=false;
        refreshMiniPipParams();
    }
    private PendingIntent miniCommand(String action,int request){
        Intent intent=new Intent(this,PlaybackSessionService.class);intent.setAction(action);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        return PendingIntent.getService(this,request,intent,flags);
    }
    private PictureInPictureParams miniPipParams(boolean automatic){
        PictureInPictureParams.Builder params=new PictureInPictureParams.Builder().setAspectRatio(new Rational(16,9));
        RemoteAction toggle=new RemoteAction(Icon.createWithResource(this,android.R.drawable.ic_media_play),
            "재생·일시정지","재생·일시정지",miniCommand(PlaybackSessionService.ACTION_TOGGLE,9841));
        RemoteAction stop=new RemoteAction(Icon.createWithResource(this,android.R.drawable.ic_menu_close_clear_cancel),
            "재생 종료","재생 종료",miniCommand(PlaybackSessionService.ACTION_STOP,9842));
        RemoteAction listen=new RemoteAction(Icon.createWithResource(this,android.R.drawable.ic_lock_silent_mode_off),
            "듣기 모드","작은 화면을 닫고 듣기 모드로 전환",miniCommand(PlaybackSessionService.ACTION_PIP_LISTEN,9844));
        params.setActions(java.util.Arrays.asList(toggle,listen,stop));
        if(miniPlayer!=null){
            Rect rect=new Rect();
            if(miniPlayer.videoView().getGlobalVisibleRect(rect)&&rect.width()>0&&rect.height()>0)
                params.setSourceRectHint(rect);
        }
        if(Build.VERSION.SDK_INT>=31){params.setSeamlessResizeEnabled(true);params.setAutoEnterEnabled(automatic);}
        if(Build.VERSION.SDK_INT>=33){
            Intent close=new Intent(this,PipCloseReceiver.class).setAction("com.church.recordmod.CLOSE_PIP");
            PendingIntent action=PendingIntent.getBroadcast(this,9843,close,
                PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
            params.setCloseAction(new RemoteAction(Icon.createWithResource(this,android.R.drawable.ic_menu_close_clear_cancel),
                "작은 화면 닫기","작은 화면을 닫고 재생을 종료해요",action));
        }
        return params.build();
    }
    void refreshMiniPipParams(){
        if(Build.VERSION.SDK_INT<26||isFinishing())return;
        PlaybackSessionService session=PlaybackSessionService.get();
        boolean automatic=!internalNavigation&&!MobilePlayerActivity.hasActivePip()&&
            session!=null&&session.isPlaying()&&!session.isListeningMode()&&
            AppSettings.enabled(this,AppSettings.PIP_HOME)&&miniPlayer!=null&&
            miniPlayer.getVisibility()==View.VISIBLE;
        try{setPictureInPictureParams(miniPipParams(automatic));}catch(Exception ignored){}
    }
    @Override protected void onUserLeaveHint(){
        super.onUserLeaveHint();
        PlaybackSessionService session=PlaybackSessionService.get();
        if(internalNavigation||inMiniPip||MobilePlayerActivity.hasActivePip()||
            session==null||!session.isPlaying()||session.isListeningMode()||
            !AppSettings.enabled(this,AppSettings.PIP_HOME))return;
        if(Build.VERSION.SDK_INT>=31)refreshMiniPipParams();
        if(Build.VERSION.SDK_INT>=26&&miniPlayer!=null&&miniPlayer.getVisibility()==View.VISIBLE)
            try{enterPictureInPictureMode(miniPipParams(false));}catch(Exception ignored){}
    }
    @Override public void onPictureInPictureModeChanged(boolean pip,Configuration configuration){
        super.onPictureInPictureModeChanged(pip,configuration);
        if(inMiniPip&&!pip&&!keepAudioFromPip)miniPipExitPending=true;
        inMiniPip=pip;
        if(appHeader!=null)appHeader.setVisibility(pip?View.GONE:View.VISIBLE);
        if(subHeaderSlot!=null&&pip)subHeaderSlot.setVisibility(View.GONE);
        if(contentStage!=null)contentStage.setVisibility(pip?View.GONE:View.VISIBLE);
        if(navDivider!=null)navDivider.setVisibility(pip?View.GONE:View.VISIBLE);
        if(bottomTabs!=null)bottomTabs.setVisibility(pip?View.GONE:View.VISIBLE);
        if(categoryScroll!=null)categoryScroll.setVisibility(View.GONE);
        if(miniPlayer!=null){
            miniPlayer.setPipLayout(pip);
            miniPlayer.setLayoutParams(new LinearLayout.LayoutParams(-1,pip?-1:-2));
            if(!pip){miniPlayer.refresh();rebuildTabs();}
        }
    }
    @Override protected void onStop(){
        if(internalNavigation&&miniPlayer!=null)miniPlayer.releaseSurface();
        if(miniPipExitPending&&!keepAudioFromPip&&!foreground&&!isChangingConfigurations()){
            miniPipExitPending=false;
            PlaybackSessionService.command(this,PlaybackSessionService.ACTION_STOP);
        }
        super.onStop();
    }
    static void closeMiniPipFromAction(){
        MobileHomeActivity home=visibleHome.get();
        if(home!=null&&Build.VERSION.SDK_INT>=26&&home.isInPictureInPictureMode())
            home.runOnUiThread(home::finish);
    }
    static void listenFromPip(){
        MobileHomeActivity home=visibleHome.get();
        if(home==null)return;
        home.runOnUiThread(()->{
            if(!(home.inMiniPip || (Build.VERSION.SDK_INT>=26&&home.isInPictureInPictureMode())))return;
            home.keepAudioFromPip=true;
            home.miniPipExitPending=false;
            if(home.miniPlayer!=null)home.miniPlayer.releaseSurface();
            home.finish();
        });
    }
    int pageGeneration(){return generation;}
    Handler uiHandler(){return handler;}
    java.util.concurrent.ExecutorService savedLookup(){return savedLookup;}
    java.util.concurrent.ExecutorService pageWorkers(){return workers;}
    String screenMode(){return current;}
    LinearLayout sermonList(){return sermons.list();}
    String accountId(){return userId;}
    void bumpGeneration(){generation++;}
    ScrollView activeScroll(){return scroll;}
    void clearVideoCards(){videoCards.clear();}
    void forgetCard(View card){videoCards.forget(card);}
    void useContentTarget(LinearLayout target){contentTarget=target;}
    LinearLayout searchList(){return videoSearch.items();}
    String catalogKey(){return currentKey;}
    void setCatalogKey(String key){currentKey=key==null?"":key;}
    void setBrowseBack(String mode){browseBack=mode;}
    void clearBackTimer(){lastHomeBackAt=0L;}
    void setCategoryTitle(String title){selectedCategoryTitle=title;}
    void resetPage(){currentPage=1;}
    void openYbsGroup(String key){ybs.showYbsGroup(key);}
    void assignScreen(String mode){current=mode;}
    void chooseScreen(String mode){choose(mode);}
    void chooseScreen(String mode,boolean backward){choose(mode,backward);}
    boolean isForeground(){return foreground;}
    LinearLayout homePage(){return page;}
    LinearLayout forcedContent(){return contentTarget;}
    int dp(float n){return (int)(n*getResources().getDisplayMetrics().density+0.5f);}
    TextView text(String msg,int sp,int color,boolean strong){
        TextView t=new TextView(this);
        t.setText(msg);t.setTextSize(sp);t.setTextColor(color);t.setLineSpacing(0,1.2f);
        t.setTypeface(AppleStyle.font(this,strong));t.setLetterSpacing(-0.01f);
        return t;
    }
    LinearLayout column(){
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }
    LinearLayout row(){
        LinearLayout l=new LinearLayout(this);
        l.setGravity(Gravity.CENTER_VERTICAL);
        l.setOrientation(LinearLayout.HORIZONTAL);
        return l;
    }
    GradientDrawable bg(int color,int radius){
        return AppleStyle.rounded(this,color,radius);
    }
    Button button(String title){
        return AppleStyle.button(this,title,false);
    }
    LinearLayout.LayoutParams verticalSpace(int top,int bottom){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);p.bottomMargin=dp(bottom);
        return p;
    }
    private void buildFrame(){
        AppleStyle.window(this);
        LinearLayout all=column();
        appFrame=all;
        all.setBackgroundColor(AppleStyle.CANVAS);
        LinearLayout head=row();
        appHeader=head;
        head.setPadding(dp(16),dp(8),dp(12),dp(8));
        android.widget.ImageView logo=new android.widget.ImageView(this);
        appLogo=logo;
        logo.setContentDescription("연세중앙교회");
        logo.setAdjustViewBounds(true);
        logo.setScaleType(android.widget.ImageView.ScaleType.FIT_START);
        refreshHeaderLogo();
        if(Build.VERSION.SDK_INT>=28)logo.setAccessibilityHeading(true);
        logo.setAccessibilityDelegate(new View.AccessibilityDelegate(){
            @Override public void onInitializeAccessibilityNodeInfo(View view,
                android.view.accessibility.AccessibilityNodeInfo info){
                super.onInitializeAccessibilityNodeInfo(view,info);
                if("home".equals(current)&&!board.editing())
                    info.addAction(new android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction(
                        android.view.accessibility.AccessibilityNodeInfo.ACTION_LONG_CLICK,"홈 편집"));
            }
            @Override public boolean performAccessibilityAction(View view,int action,Bundle args){
                if(action==android.view.accessibility.AccessibilityNodeInfo.ACTION_LONG_CLICK&&
                    "home".equals(current)&&!board.editing()){
                    board.setHomeEditing(true);
                    return true;
                }
                return super.performAccessibilityAction(view,action,args);
            }
        });
        LinearLayout.LayoutParams logoParams=new LinearLayout.LayoutParams(-2,dp(32));
        logo.setMaxWidth(dp(230));
        logo.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
        head.addView(logo,logoParams);
        homeTitle=text("연세중앙교회 로고스박스",16,AppleStyle.INK,true);
        homeTitle.setPadding(dp(10),0,dp(4),0);
        homeTitle.setSingleLine(true);
        homeTitle.setEllipsize(android.text.TextUtils.TruncateAt.END);
        head.addView(homeTitle,new LinearLayout.LayoutParams(0,-2,1));
        appTitle=text("홈 편집",22,AppleStyle.INK,true);
        appTitle.setVisibility(View.GONE);
        head.addView(appTitle,new LinearLayout.LayoutParams(0,-2,1));
        headerSpace=new View(this);
        head.addView(headerSpace,new LinearLayout.LayoutParams(0,1));
        homeEdit=AppleStyle.button(this,"완료",true);
        homeEdit.setTextSize(13);
        homeEdit.setMinHeight(dp(40));
        homeEdit.setMinimumHeight(dp(40));
        homeEdit.setOnClickListener(v->board.setHomeEditing(false));
        addHomeCard=AppleStyle.button(this,"카드 추가",false);
        AppleStyle.quietAction(addHomeCard,false);
        addHomeCard.setTextSize(13);
        addHomeCard.setMinHeight(dp(40));
        addHomeCard.setMinimumHeight(dp(40));
        addHomeCard.setOnClickListener(v->board.showHomeCardChoices());
        head.addView(addHomeCard,new LinearLayout.LayoutParams(-2,-2));
        head.addView(homeEdit,new LinearLayout.LayoutParams(-2,-2));
        android.widget.ImageButton refresh=LogosIcons.button(this,LogosIcons.Icon.REFRESH,"홈 카드와 목록 새로고침");
        homeRefresh=refresh;
        AppleStyle.quietAction(refresh,false);
        refresh.setImageTintList(android.content.res.ColorStateList.valueOf(AppleStyle.INK));
        refresh.setOnClickListener(v->{
            v.animate().rotationBy(360f).setDuration(600).start();
            refreshHomeContent();
        });
        LinearLayout.LayoutParams refreshP=new LinearLayout.LayoutParams(dp(44),dp(44));
        refreshP.leftMargin=dp(2);
        head.addView(refresh,refreshP);
        // Reservation belongs in tools, not in a second oversized header action.
        // Keep a single, predictable settings shortcut here.
        android.widget.ImageButton settings=LogosIcons.button(this,LogosIcons.Icon.SETTINGS,"설정 열기");
        homeSettings=settings;
        AppleStyle.quietAction(settings,false);
        settings.setOnClickListener(v->LogosMotion.start(this,new Intent(this,SettingsActivity.class)));
        LinearLayout.LayoutParams settingsP=new LinearLayout.LayoutParams(dp(44),dp(44));
        settingsP.leftMargin=dp(2);
        head.addView(settings,settingsP);
        head.setMinimumHeight(dp(56));
        all.addView(head,new LinearLayout.LayoutParams(-1,-2));
        subHeaderSlot=new FrameLayout(this);
        subHeaderSlot.setVisibility(View.GONE);
        all.addView(subHeaderSlot,new LinearLayout.LayoutParams(-1,-2));
        HorizontalScrollView hscroll=new HorizontalScrollView(this);
        categoryScroll=hscroll;
        hscroll.setHorizontalScrollBarEnabled(false);
        hscroll.setFillViewport(false);
        tabs=row();
        tabs.setPadding(dp(16),dp(2),dp(16),dp(6));
        hscroll.addView(tabs,new HorizontalScrollView.LayoutParams(-2,dp(48)));
        all.addView(hscroll,new LinearLayout.LayoutParams(-1,dp(48)));

        scroll=new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setVerticalScrollBarEnabled(false);
        attachSermonScroll(scroll);
        page=column();
        page.setPadding(dp(16),dp(4),dp(16),dp(28));
        scroll.addView(page,new ScrollView.LayoutParams(-1,-2));
        // Both old and new pages remain in this stage during 240ms navigation
        // transitions. The persistent app header and tabs never flash.
        contentStage=new FrameLayout(this);
        contentStage.setBackgroundColor(AppleStyle.CANVAS);
        contentStage.addView(scroll,new FrameLayout.LayoutParams(-1,-1));
        all.addView(contentStage,new LinearLayout.LayoutParams(-1,0,1));

        miniPlayer=new MiniPlaybackBar(this);
        all.addView(miniPlayer,new LinearLayout.LayoutParams(-1,-2));

        View divider=new View(this);
        navDivider=divider;
        divider.setBackgroundColor(AppleStyle.SEPARATOR);
        all.addView(divider,new LinearLayout.LayoutParams(-1,Math.max(1,dp(1))));
        bottomTabs=row();
        bottomTabs.setBackgroundColor(AppleStyle.SURFACE);
        bottomTabs.setPadding(dp(8),dp(4),dp(8),dp(4));
        all.addView(bottomTabs,new LinearLayout.LayoutParams(-1,-2));
        rebuildTabs();
        wideRoot=FoldableLayout.attach(this,all);
        setContentView(wideRoot);
        // Targeting API 36 draws edge-to-edge: pad below the bars before the first frame and
        // keep an opaque canvas behind them, so no stale pixels remain under the status bar.
        AppleStyle.edgeToEdge(this,false);
        if(Build.VERSION.SDK_INT>=31){
            handler.post(()->{
                getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(AppleStyle.CANVAS));
                if(wideRoot!=null)wideRoot.setBackgroundColor(AppleStyle.CANVAS);
            });
        }
        ImeChrome.install(this,bottomTabs,navDivider,()->inMiniPip,
            visible->{
                if(imeKeyboardVisible!=visible){
                    imeKeyboardVisible=visible;
                    miniPlayer.setImeHidden(visible);
                    refreshMiniPipParams();
                }
                if(!visible){
                    EditText recentSearch=videoSearch.recentField();
                    if(recentSearch!=null&&recentSearch.isFocused())
                        recentSearch.clearFocus();
                    if(homeSearchField!=null&&homeSearchField.isFocused())
                        homeSearchField.clearFocus();
                }
                syncSearchHistoryPanels();
            });
    }
    void syncSearchHistoryPanels(){
        if("home".equals(current))
            applySearchHistoryPanel(board.searchHistory(),homeSearchField);
        if("search".equals(current))
            applySearchHistoryPanel(videoSearch.recentPanel(),videoSearch.recentField());
    }
    private void applySearchHistoryPanel(LinearLayout panel,EditText field){
        if(panel==null||field==null||!panel.isAttachedToWindow())return;
        if(!SearchRecentHistory.shouldShow(imeKeyboardVisible,field.hasFocus())){
            if(panel.getVisibility()==View.VISIBLE)hideSearchHistoryPanel(panel);
            return;
        }
        if(panel.getVisibility()==View.VISIBLE&&panel.getChildCount()>0)return;
        videoSearch.renderRecentSearches(panel,field);
        if(panel.getChildCount()==0)return;
        panel.setVisibility(View.VISIBLE);
        panel.post(()->{
            if(!panel.isShown()||!field.hasFocus())return;
            // ponytail: Bring the field and first history row into view; the rest can scroll.
            panel.requestRectangleOnScreen(new Rect(0,-field.getHeight(),panel.getWidth(),
                Math.min(panel.getHeight(),dp(100))),true);
        });
        if(motionEnabled()){
            panel.setAlpha(0f);
            panel.animate().alpha(1f).setDuration(150).start();
        }else panel.setAlpha(1f);
    }
    void hideSearchHistoryPanel(LinearLayout panel){
        panel.animate().cancel();
        panel.setVisibility(View.GONE);
        panel.setAlpha(1f);
    }
    private boolean motionEnabled(){
        return Build.VERSION.SDK_INT<26||android.animation.ValueAnimator.areAnimatorsEnabled();
    }
    private String bottomNavTab(){
        if("home".equals(current))return "home";
        if("live".equals(current))return "live";
        if("library".equals(current))return "library";
        if(isBrowseMode(current)&&("home".equals(browseBack)||"live".equals(browseBack)))return browseBack;
        return "more";
    }
    void setSubHeader(String title){
        subHeaderTitle=title;
        if(subHeaderSlot==null)return;
        subHeaderSlot.removeAllViews();
        if(title!=null&&!title.isEmpty()){
            subHeaderSlot.addView(AppleStyle.screenHeader(this,title),new FrameLayout.LayoutParams(-1,-2));
            subHeaderSlot.setVisibility(View.VISIBLE);
        }else{
            subHeaderSlot.setVisibility(View.GONE);
        }
        if(appHeader!=null)appHeader.setVisibility("library".equals(current)||subHeaderTitle!=null?View.GONE:View.VISIBLE);
    }
    void rebuildTabs(){
        updateHomeEditHeader();
        if(subHeaderSlot!=null)subHeaderSlot.setVisibility(subHeaderTitle!=null?View.VISIBLE:View.GONE);
        appHeader.setVisibility("library".equals(current)||subHeaderTitle!=null?View.GONE:View.VISIBLE);
        // Home and video lists both need the same category row.
        if(categoryScroll!=null){
            boolean showCategories="home".equals(current)||(isBrowseMode(current)
                &&!"search".equals(current)&&!"sermons".equals(current)
                &&!"ybstv".equals(current)&&!"ybs_search".equals(current));
            categoryScroll.setVisibility(showCategories?View.VISIBLE:View.GONE);
        }
        tabs.removeAllViews();
        addTab("worship","예배");
        addTab("praise","찬양");
        addTab("prayer","기도음악");
        addTab("replay","다시보기");
        addTab("news","뉴스");
        addTab("culture","문화·행사");
        addTab("special","기획·특집");
        addTab("kids","어린이");
        addTab("search","검색");

        LogosNavigation.fill(this,bottomTabs,bottomNavTab(),tab->choose(tab,false,true));
    }
    private boolean categorySelected(String code){
        return ("worship".equals(code)&&"sermons".equals(current))||code.equals(current)||(("category".equals(current)||
            "ybs_group".equals(current)||"ybs_list".equals(current))&&
            (("B139".equals(currentKey)&&"worship".equals(code))||
            ("B140".equals(currentKey)&&"praise".equals(code))||
            ("B141".equals(currentKey)&&"news".equals(code))||
            ("B142".equals(currentKey)&&"culture".equals(code))||
            ("B143".equals(currentKey)&&"special".equals(code))||
            ("B144".equals(currentKey)&&"kids".equals(code))||
            ("P000".equals(currentKey)&&"prayer".equals(code))));
    }
    private void addTab(String code,String title){
        boolean selected=categorySelected(code);
        Button b=AppleStyle.button(this,title,selected);
        b.setTextSize(13);
        b.setMinHeight(dp(36));
        b.setMinimumHeight(dp(36));
        b.setPadding(dp(14),0,dp(14),0);
        b.setContentDescription(title+(selected?" 선택됨":"")+" 상단 메뉴");
        GradientDrawable chipBg=AppleStyle.rounded(this,selected?AppleStyle.SOFT_RED:AppleStyle.SURFACE,999);
        chipBg.setStroke(Math.max(1,dp(1)),selected?AppleStyle.ACCENT:AppleStyle.CARD_BORDER);
        b.setBackground(AppleStyle.pressable(this,chipBg));
        b.setTextColor(selected?AppleStyle.ACCENT:AppleStyle.SECONDARY);
        b.setTypeface(AppleStyle.font(this,selected));
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-2,dp(36));
        p.leftMargin=0;p.rightMargin=dp(7);
        tabs.addView(b,p);
        b.setOnClickListener(v->choose(code));
    }
    private void bottom(String code,String symbol,String label){
        boolean selected=code.equals(current)||
            ("more".equals(code)&&(
                "category".equals(current)||"worship".equals(current)||
                "praise".equals(current)||"prayer".equals(current)||
                "replay".equals(current)||"news".equals(current)||
                "culture".equals(current)||"special".equals(current)||
                "kids".equals(current)||"search".equals(current)));
        LinearLayout item=column();
        item.setGravity(Gravity.CENTER);
        item.setContentDescription(label+(selected?" 선택됨":"")+" 하단 탭");
        item.setClickable(true);
        item.setFocusable(true);
        item.setPadding(0,dp(6),0,dp(4));
        item.setBackground(bg(AppleStyle.SURFACE,999));
        TextView icon=text(symbol,18,selected?AppleStyle.ACCENT:AppleStyle.TERTIARY,true);
        icon.setGravity(Gravity.CENTER);
        if(selected){
            icon.setBackground(bg(AppleStyle.SOFT_RED,999));
            icon.setPadding(dp(12),dp(2),dp(12),dp(2));
        }
        item.addView(icon);
        TextView caption=text(label,11,selected?AppleStyle.ACCENT:AppleStyle.SECONDARY,selected);
        caption.setGravity(Gravity.CENTER);
        item.addView(caption);
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,dp(58),1);
        p.leftMargin=dp(3);p.rightMargin=dp(3);
        bottomTabs.addView(item,p);
        item.setOnClickListener(v->{
            if("library".equals(code)){
                LogosMotion.start(this,new Intent(this,RecordingLibraryActivity.class));
                return;
            }
            choose(code);
        });
    }
    /** Transition between living ScrollViews rather than clearing the same
     *  view on every tab press. Old page stays visible until the new frame is
     *  ready; no black/empty frame or Activity recreation.
     */
    private boolean scrollHasVisibleContent(ScrollView candidate){
        if(candidate==null||candidate.getChildCount()==0)return false;
        View inner=candidate.getChildAt(0);
        return inner instanceof ViewGroup&&((ViewGroup)inner).getChildCount()>0;
    }
    private ScrollView findBackdropScroll(){
        for(int i=contentStage.getChildCount()-1;i>=0;i--){
            View child=contentStage.getChildAt(i);
            if(child instanceof ScrollView&&scrollHasVisibleContent((ScrollView)child))
                return (ScrollView)child;
        }
        return null;
    }
    void transitionContent(boolean forward){
        transitionContent(forward,null,false);
    }
    private void transitionContent(boolean forward,ScrollView reuse,boolean bottomTab){
        if(contentStage==null)return;
        videoCards.clear();
        transitionTicket++;
        final int ticket=transitionTicket;
        for(int i=0;i<contentStage.getChildCount();i++){
            View child=contentStage.getChildAt(i);
            child.animate().cancel();
            child.setAlpha(1f);
            child.setTranslationX(0f);
        }
        if(firstScene){
            firstScene=false;
            page.removeAllViews();
            scroll.scrollTo(0,0);
            return;
        }
        ScrollView outgoing=scroll;
        if(!scrollHasVisibleContent(outgoing)){
            if(outgoing.getParent()==contentStage)contentStage.removeView(outgoing);
            outgoing=findBackdropScroll();
        }
        for(int i=contentStage.getChildCount()-1;i>=0;i--){
            View child=contentStage.getChildAt(i);
            if(child==outgoing)continue;
            child.animate().cancel();
            if(child instanceof ScrollView&&!scrollHasVisibleContent((ScrollView)child))
                contentStage.removeView(child);
            else if(child!=outgoing)contentStage.removeView(child);
        }
        if(reuse!=null){
            scroll=reuse;
            page=cachedHomePage;
        }else{
            scroll=new ScrollView(this);
            scroll.setBackgroundColor(AppleStyle.CANVAS);
            scroll.setFillViewport(true);
            scroll.setVerticalScrollBarEnabled(false);
            attachSermonScroll(scroll);
            page=column();
            page.setPadding(dp(16),dp(4),dp(16),dp(28));
            scroll.addView(page,new ScrollView.LayoutParams(-1,-2));
        }
        contentStage.addView(scroll,new FrameLayout.LayoutParams(-1,-1));
        // iOS-like: bottom tabs and other home content switches use one short fade (150ms),
        // new content on top of the old one; no sideways slide.
        android.util.Log.i("LogosboxMotion","TAB_FADE 150ms bottomTab="+bottomTab+" forward="+forward);
        final ScrollView previous=outgoing;
        LogosMotion.crossFade(scroll,previous,previous==null?null:()->{
            if(ticket!=transitionTicket)return;
            if(previous.getParent()==contentStage)contentStage.removeView(previous);
            previous.setAlpha(1f);
            previous.setTranslationX(0f);
        });
    }
    private int tabOrder(String m){
        if("home".equals(m))return 0;
        if("live".equals(m))return 1;
        if("library".equals(m))return 2;
        if("more".equals(m))return 100;
        if("worship".equals(m)||"sermons".equals(m))return 10;
        if("praise".equals(m))return 11;
        if("prayer".equals(m))return 12;
        if("replay".equals(m))return 13;
        if("news".equals(m))return 14;
        if("culture".equals(m))return 15;
        if("special".equals(m))return 16;
        if("kids".equals(m))return 17;
        if("search".equals(m))return 18;
        if("ybstv".equals(m)||"ybs_group".equals(m)||"ybs_list".equals(m)||"ybs_search".equals(m))return 25;
        if("video_menu".equals(m)||"audio_tools".equals(m)||"category".equals(m))return 30;
        return 50;
    }
    LinearLayout resultsParent(){
        return contentTarget==null?page:contentTarget;
    }
    void choose(String mode){
        choose(mode,false);
    }
    /** @param backward true when returning toward a parent tab (system Back). */
    void choose(String mode,boolean backward){
        choose(mode,backward,false);
    }
    void choose(String mode,boolean backward,boolean bottomTab){
        if(bottomTab&&mode.equals(current))return;
        AppLog.i("LogosboxHome","TAB_CHOOSE from="+current+" to="+mode+" bottomTab="+bottomTab
            +PlaybackSessionService.stateSummary());
        board.cancelDrag();
        if("home".equals(current)&&!"home".equals(mode))board.pauseHomeLive();
        board.stopEditingQuietly();
        if("worship".equals(mode))mode="sermons";
        mode=ybs.validatedYbsMode(mode);
        if("library".equals(mode)&&!"library".equals(current))libraryBack=current;
        if(libraryScreen!=null){libraryScreen.pause();libraryScreen=null;}
        // Keep the browse entry point across category changes and YBSTV screens.
        if(isBrowseMode(mode)&&!isBrowseMode(current)&&!backward)
            browseBack="home".equals(current)||"live".equals(current)||"video_menu".equals(current)?current:"more";
        lastHomeBackAt=0L;
        boolean forward=!backward && tabOrder(mode)>tabOrder(current);
        boolean restoreHome="home".equals(mode)&&homeContentReady&&cachedHomeScroll!=null;
        cacheHomeIfLeaving();
        generation++;
        videoSearch.closeFeed();
        current=mode;
        currentPage=1;
        setSubHeader(null);
        live.reset();
        transitionContent(forward,restoreHome?cachedHomeScroll:null,bottomTab);
        loadCurrentMode(restoreHome);
        if(bottomTab){
            rebuildTabs();
            return;
        }
        final int job=generation;
        handler.post(()->{
            if(job!=generation||isFinishing())return;
            rebuildTabs();
        });
    }
    private void loadCurrentMode(boolean restoreHome){
        if("home".equals(current)){
            if(restoreHome){
                scroll=cachedHomeScroll;
                page=cachedHomePage;
                scroll.scrollTo(0,cachedHomeScrollY);
                scroll.post(board::syncHomeLivePreview);
                board.resumeHomeLive();
            }else{
                board.loadHome();
                homeContentReady=true;
                cachedHomeScroll=scroll;
                cachedHomePage=page;
                cachedHomeScrollY=scroll.getScrollY();
            }
            syncSearchHistoryPanels();
            scheduleRecordingStatus();
            return;
        }
        else if("praise".equals(current))categories.show("찬양","B140",false);
        else if("replay".equals(current))categories.showReplay();
        else if("news".equals(current))categories.show("뉴스","B141",false);
        else if("culture".equals(current))categories.show("문화·행사","B142",false);
        else if("special".equals(current))categories.show("기획·특집","B143",false);
        else if("kids".equals(current))categories.show("어린이","B144",false);
        else if("prayer".equals(current))categories.show("기도음악","P000",false);
        else if("category".equals(current)){
            if(selectedCategoryTitle==null)choose("home",true);
            else categories.fetch(selectedCategoryTitle,currentKey,1,false);
        }
        else if("live".equals(current))live.show();
        else if("library".equals(current)){
            // Keep the existing shell and video surface attached across all four tabs.
            libraryScreen=new RecordingLibraryScreen(this,scroll,page,false,()->{},libraryState);
            libraryState=null;
            libraryScreen.show();
            if(foreground)libraryScreen.resume();
        }
        else if("search".equals(current)){
            if(videoSearch.query().isEmpty())videoSearch.renderSearch();else videoSearch.searchResults(videoSearch.query());
        }
        else if("sermons".equals(current))renderSermons();
        else if("ybstv".equals(current))ybs.renderYbsIndex();
        else if("ybs_group".equals(current)||"ybs_list".equals(current)||"ybs_search".equals(current))
            ybs.renderYbsDetail();
        else if("video_menu".equals(current))renderVideoMenu();
        else if("audio_tools".equals(current))renderAudioTools();
        else if("more".equals(current))renderMore();
    }
    private void renderMore(){
        page.addView(AppleStyle.sectionLabel(this,"교회 안내"),verticalSpace(0,0));
        LinearLayout church=menuGroup();
        addMenuAction(church,"교회주보",LogosIcons.Icon.DOCUMENT,()->openChurchGuide(ChurchGuideActivity.BULLETINS));
        addMenuAction(church,"교우소식",LogosIcons.Icon.NEWS,()->openChurchGuide(ChurchGuideActivity.NEWS));
        addMenuAction(church,"예배안내",LogosIcons.Icon.CALENDAR,()->openChurchGuide(ChurchGuideActivity.WORSHIP));
        addMenuAction(church,"연세뉴스",LogosIcons.Icon.NEWS,()->openChurchGuide(ChurchGuideActivity.NEWSPAPER));

        page.addView(AppleStyle.sectionLabel(this,"영상"),verticalSpace(0,0));
        LinearLayout videos=menuGroup();
        addMenuAction(videos,"영상 검색",LogosIcons.Icon.SEARCH,()->choose("search"));
        addMenuAction(videos,"영상 둘러보기",LogosIcons.Icon.PLAY,()->choose("video_menu"));

        page.addView(AppleStyle.sectionLabel(this,"녹음·녹화"),verticalSpace(0,0));
        LinearLayout tools=menuGroup();
        addMenuActivity(tools,"녹화·녹음 예약",LogosIcons.Icon.CALENDAR,RecordingScheduleActivity.class);
        addMenuAction(tools,"음성 편집·말씀 정리",LogosIcons.Icon.EDIT,()->choose("audio_tools"));
    }
    private void renderVideoMenu(){
        setSubHeader("영상 둘러보기");
        page.addView(AppleStyle.sectionLabel(this,"예배·찬양"),verticalSpace(0,0));
        LinearLayout worship=menuGroup();
        addMenuAction(worship,"예배 · 연도별 보기",LogosIcons.Icon.PLAY,()->choose("sermons"));
        addMenuAction(worship,"찬양",LogosIcons.Icon.HEADPHONES,()->choose("praise"));
        addMenuAction(worship,"기도음악",LogosIcons.Icon.HEADPHONES,()->choose("prayer"));
        addMenuAction(worship,"다시보기",LogosIcons.Icon.PLAY,()->choose("replay"));
        page.addView(AppleStyle.sectionLabel(this,"방송 프로그램"),verticalSpace(0,0));
        LinearLayout programs=menuGroup();
        addMenuAction(programs,"YBSTV 뉴스 영상",LogosIcons.Icon.NEWS,()->choose("news"));
        addMenuAction(programs,"문화·행사",LogosIcons.Icon.CALENDAR,()->choose("culture"));
        addMenuAction(programs,"기획·특집",LogosIcons.Icon.PLAY,()->choose("special"));
        addMenuAction(programs,"어린이",LogosIcons.Icon.PLAY,()->choose("kids"));
        addMenuAction(programs,"YBSTV 세부 분류",LogosIcons.Icon.DOCUMENT,()->choose("ybstv"));
    }
    private void renderAudioTools(){
        setSubHeader("음성 편집·말씀 정리");
        LinearLayout tools=menuGroup();
        addMenuActivity(tools,"음성·음악 편집",LogosIcons.Icon.EDIT,AudioEditorActivity.class);
        addMenuActivity(tools,"NotebookLM으로 말씀 정리",LogosIcons.Icon.DOCUMENT,NotebookShareActivity.class);
    }
    void openChurchGuide(String screen){
        prepareInternalNavigation();
        LogosMotion.start(this,new Intent(this,ChurchGuideActivity.class)
            .putExtra(ChurchGuideActivity.EXTRA_SCREEN,screen));
    }
    private void renderSermons(){
        sermons.show();
    }
    private void attachSermonScroll(ScrollView target){
        target.getViewTreeObserver().addOnScrollChangedListener(()->{
            board.scheduleLiveSync(target);
            maybeExpandSermons(target);videoSearch.maybeExpandGlobalSearch(target);
        });
    }
    private void maybeExpandSermons(ScrollView target){
        sermons.maybeExpand(target);
    }
    void removeDownloadBindings(View card){
        videoCards.forget(card);
    }
    /** "2026-11-22" → "11월 22일" (meta line shows the date once, human-readable). */
    static String readableDate(String date){
        java.util.regex.Matcher m=java.util.regex.Pattern.compile("^(\\d{4})[-.](\\d{1,2})[-.](\\d{1,2})").matcher(date==null?"":date.trim());
        if(!m.find())return date==null?"":date;
        return Integer.parseInt(m.group(2))+"월 "+Integer.parseInt(m.group(3))+"일";
    }
    void addMergedSermon(MergedSermons.Entry entry){
        try{
            String url=entry.streamUrl.isEmpty()?entry.detailUrl:entry.streamUrl;
            if(url.isEmpty())return;
            JSONObject item=new JSONObject();
            item.put("title",entry.title);item.put("date",readableDate(entry.date)+(entry.category.isEmpty()?"":" · "+entry.category));
            item.put("offline_date",entry.date);
            item.put("offline_id",entry.identity());item.put("offline_alt",entry.alternateTitle);
            String topicLabel=sermons.topicLabel(entry.identity());
            if(topicLabel!=null)item.put("topic_label",topicLabel);
            item.put("thumbnail",entry.thumbnail);item.put("url",url);
            YbsCatalog.Video website=new YbsCatalog.Video(entry.title,entry.detailUrl,entry.thumbnail,entry.date);
            Runnable play=()->{if(!entry.streamUrl.isEmpty())openStream(entry.streamUrl,entry.title,entry.date,
                    entry.thumbnail,entry.identity(),entry.alternateTitle);
                else ybs.openYbsVideo(website,false,entry.identity(),entry.alternateTitle);};
            Runnable save=()->{if(!entry.streamUrl.isEmpty())startOfflineDownload(entry.streamUrl,entry.title,entry.date,entry.thumbnail,entry.identity(),entry.alternateTitle);
                else ybs.openYbsVideo(website,true,entry.identity(),entry.alternateTitle);};
            Runnable saveAudio="search".equals(current)?()->{
                if(!entry.streamUrl.isEmpty())startOfflineDownload(entry.streamUrl,entry.title,entry.date,
                    entry.thumbnail,entry.identity(),entry.alternateTitle,true);
                else ybs.openYbsVideo(website,true,entry.identity(),entry.alternateTitle,true);
            }:null;
            addVideo(item,"B139",play,save,saveAudio);
        }catch(Exception error){AppLog.w("LogosboxSermons","Cannot render sermon",error);}
    }
    LinearLayout menuGroup(){
        return menuGroup(page);
    }
    LinearLayout menuGroup(LinearLayout parent){
        LinearLayout group=column();
        group.setBackground(AppleStyle.cardBackground(this));
        AppleStyle.styleCardElevation(group);
        group.setClipToOutline(true);
        parent.addView(group,verticalSpace(4,14));
        return group;
    }



    private void refreshHeaderLogo(){
        if(appLogo==null)return;
        LogosWordmark.bindHeader(appLogo,this);
    }

    void updateHomeEditHeader(){
        if(appLogo!=null){
            if(!board.editing())refreshHeaderLogo();
            appLogo.setVisibility(board.editing()?View.GONE:View.VISIBLE);
        }
        if(homeTitle!=null)homeTitle.setVisibility(board.editing()?View.GONE:View.VISIBLE);
        if(appTitle!=null){
            appTitle.setVisibility(board.editing()?View.VISIBLE:View.GONE);
            if(board.editing())appTitle.setText("홈 편집");
        }
        if(headerSpace!=null)headerSpace.setVisibility(board.editing()?View.GONE:View.VISIBLE);
        homeEdit.setVisibility(board.editing()?View.VISIBLE:View.GONE);
        addHomeCard.setVisibility(board.editing()?View.VISIBLE:View.GONE);
        addHomeCard.setEnabled(board.cards().size()<HomeLayout.Card.values().length);
        if(homeRefresh!=null)
            homeRefresh.setVisibility("home".equals(current)&&!board.editing()?View.VISIBLE:View.GONE);
        homeSettings.setVisibility(board.editing()?View.GONE:View.VISIBLE);
    }


    private void addMenuActivity(LinearLayout group,String label,LogosIcons.Icon icon,Class<?> destination){
        addMenuAction(group,label,icon,()->{
            prepareInternalNavigation();
            LogosMotion.start(this,new Intent(this,destination));
        });
    }
    private void addMenuAction(LinearLayout group,String label,Runnable action){
        addMenuAction(group,label,null,action);
    }
    LinearLayout addMenuAction(LinearLayout group,String label,LogosIcons.Icon icon,Runnable action){
        if(group.getChildCount()>0)AppleStyle.addDivider(group,icon!=null?64:16);
        LinearLayout item=row();item.setPadding(dp(16),0,dp(16),0);
        item.setContentDescription(label);item.setClickable(true);item.setFocusable(true);
        android.util.TypedValue value=new android.util.TypedValue();
        if(getTheme().resolveAttribute(android.R.attr.selectableItemBackground,value,true))
            item.setBackgroundResource(value.resourceId);
        TextView title=text(label,15,AppleStyle.INK,true);title.setSingleLine(true);
        title.setEllipsize(TextUtils.TruncateAt.END);
        if(icon!=null){
            int kind=AppleStyle.pastelKind(icon,label);
            LogosIcons.pastelStart(title,icon,AppleStyle.pastelFill(kind),AppleStyle.pastelInk(kind));
        }
        item.addView(title,new LinearLayout.LayoutParams(0,-2,1));
        item.addView(LogosIcons.image(this,LogosIcons.Icon.CHEVRON,AppleStyle.TERTIARY),
            new LinearLayout.LayoutParams(dp(24),dp(24)));
        group.addView(item,new LinearLayout.LayoutParams(-1,dp(54)));
        item.setOnClickListener(v->action.run());
        return item;
    }
    void pageHeading(String main,String desc){
        pageHeading(page,main,desc);
    }
    void pageHeading(LinearLayout parent,String main,String desc){
        pageHeading(parent,main,desc,false);
    }
    void pageHeading(LinearLayout parent,String main,String desc,boolean liveGuide){
        TextView header=text(main,21,AppleStyle.INK,true);
        header.setGravity(Gravity.CENTER);
        header.setPadding(dp(16),dp(7),dp(16),dp(7));
        parent.addView(header,verticalSpace(0,0));
        if(desc!=null&&!desc.isEmpty()){
            TextView note=text(desc,13,liveGuide?AppleStyle.GUIDE_ON_CANVAS:AppleStyle.SECONDARY,false);
            note.setGravity(Gravity.CENTER);
            note.setPadding(dp(16),0,dp(16),dp(11));
            parent.addView(note,verticalSpace(0,3));
        }
    }
    void error(String msg,Runnable retry){
        error(page,msg,retry);
    }
    void error(LinearLayout parent,String msg,Runnable retry){
        TextView details=text(msg,14,AppleStyle.SECONDARY,false);
        details.setGravity(Gravity.CENTER);
        details.setPadding(dp(12),dp(12),dp(12),dp(12));
        parent.addView(details,verticalSpace(8,6));
        if(retry!=null){
            Button b=button("다시 시도");
            parent.addView(b,verticalSpace(2,8));
            b.setOnClickListener(v->retry.run());
        }
    }
    void loading(String name){
        // Animation instead of text; name stays as accessibility description only.
        android.widget.ProgressBar spinner=new android.widget.ProgressBar(this);
        spinner.setContentDescription(name+" 불러오는 중");
        spinner.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        LinearLayout wrap=new LinearLayout(this);
        wrap.setGravity(Gravity.CENTER);
        wrap.setPadding(0,dp(26),0,dp(24));
        wrap.addView(spinner,new LinearLayout.LayoutParams(dp(36),dp(36)));
        page.addView(wrap,verticalSpace(4,8));
    }
    TextView loadingSkeleton(LinearLayout parent,int rows,String message){
        parent.removeAllViews();
        parent.setMinimumHeight(dp(rows*24+18));
        for(int i=0;i<rows;i++){
            View line=new View(this);
            GradientDrawable placeholder=bg(AppleStyle.CONTROL,8);
            placeholder.setStroke(0,0); // card edge is for cards only
            line.setBackground(placeholder);
            AppleStyle.pulse(line);
            LinearLayout.LayoutParams slot=new LinearLayout.LayoutParams(-1,dp(14));
            slot.leftMargin=dp(16);
            slot.rightMargin=dp(16);
            slot.topMargin=dp(i==0?6:10);
            parent.addView(line,slot);
        }
        parent.setContentDescription(message);
        parent.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        // Hidden status line: caller shows it (centered) only for empty/error.
        TextView status=AppleStyle.centerLabel(this,"",13,AppleStyle.SECONDARY,false);
        status.setPadding(dp(16),dp(14),dp(16),dp(14));
        status.setVisibility(View.GONE);
        parent.addView(status,new LinearLayout.LayoutParams(-1,-2));
        return status;
    }
    /** Replaces skeleton placeholders with a centered empty/error status line. */
    void showSkeletonStatus(LinearLayout parent,TextView status,String message){
        parent.removeAllViews();
        parent.setMinimumHeight(0);
        status.setText(message);
        status.setVisibility(View.VISIBLE);
        parent.addView(status,new LinearLayout.LayoutParams(-1,-2));
    }
    String encoded(String s){
        try{return URLEncoder.encode(s==null?"":s,"UTF-8");}
        catch(Exception ignored){return "";}
    }
    private String getSavedUserId(){
        try{
            Class<?> p=Class.forName("yonsei_church.yonsei.tv.utils.PreferenceManager");
            Object prefs=p.getMethod("getInstance",Context.class).invoke(null,this);
            Object id=p.getMethod("getString",String.class,String.class).invoke(prefs,"userId","");
            return id instanceof String?(String)id:"";
        }catch(Exception ignored){return "";}
    }
    String request(String endpoint)throws Exception {
        return request(endpoint,10000,15000);
    }
    private String request(String endpoint,int connectMs,int readMs)throws Exception {
        HttpURLConnection conn=ChurchHttp.openApiConnection(endpoint);
        conn.setInstanceFollowRedirects(true);
        conn.setConnectTimeout(connectMs);conn.setReadTimeout(readMs);
        conn.setRequestProperty("User-Agent","YonseiChurchMobile/1.0 Android");
        conn.setRequestProperty("Accept","application/json");
        try{
            int status=conn.getResponseCode();
            if(status<200||status>=300)throw new Exception("서버 HTTP "+status);
            InputStream in=conn.getInputStream();
            ByteArrayOutputStream out=new ByteArrayOutputStream();
            byte[] buffer=new byte[8192];
            int n;
            while((n=in.read(buffer))!=-1){
                if(out.size()+n>3*1024*1024)throw new Exception("응답이 너무 큽니다");
                out.write(buffer,0,n);
            }
            in.close();
            return new String(out.toByteArray(),StandardCharsets.UTF_8);
        }finally{conn.disconnect();}
    }
    String requestYbs(String address)throws Exception {
        return requestYbs(address,10000,15000);
    }
    String requestYbs(String address,int connectMs,int readMs)throws Exception {
        String currentUrl=address;
        for(int redirects=0;redirects<4;redirects++){
            if(!YbsCatalog.isOfficialUrl(currentUrl))throw new Exception("허용되지 않은 주소");
            HttpURLConnection conn=(HttpURLConnection)new URL(currentUrl).openConnection();
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(connectMs);conn.setReadTimeout(readMs);
            conn.setRequestProperty("User-Agent","Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36");
            conn.setRequestProperty("Accept","text/html,application/xhtml+xml");
            try{
                int status=conn.getResponseCode();
                if(status>=300&&status<400){
                    String location=conn.getHeaderField("Location");
                    if(location==null)throw new Exception("페이지 주소가 없습니다");
                    currentUrl=new URL(new URL(currentUrl),location).toExternalForm();
                    continue;
                }
                if(status<200||status>=300)throw new Exception("서버 HTTP "+status);
                try(InputStream in=conn.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()){
                    byte[] buffer=new byte[8192];int n;
                    while((n=in.read(buffer))!=-1){
                        if(out.size()+n>4*1024*1024)throw new Exception("응답이 너무 큽니다");
                        out.write(buffer,0,n);
                    }
                    return new String(out.toByteArray(),StandardCharsets.UTF_8);
                }
            }finally{conn.disconnect();}
        }
        throw new Exception("페이지 이동이 너무 많습니다");
    }
    void async(String endpoint,String label,Consumer onData,Runnable onRetry){
        final int job=generation;
        loading(label);
        workers.execute(()->{
            try{
                final String data=request(endpoint);
                handler.post(()->{
                    if(isFinishing()||job!=generation)return;
                    page.removeAllViews();
                    try{onData.got(data);}
                    catch(Exception e){error("영상 목록을 열지 못했어요.",onRetry);}
                    LogosMotion.reveal(page);
                });
            }catch(Exception e){
                handler.post(()->{
                    if(isFinishing()||job!=generation)return;
                    page.removeAllViews();
                    error("영상 목록을 불러오지 못했어요. 인터넷 연결을 확인한 뒤 다시 시도해 주세요.",onRetry);
                    LogosMotion.reveal(page);
                });
            }
        });
    }
    interface Consumer{void got(String value)throws Exception;}

    /** The live card, mini-player and bottom navigation remain mounted while
     * the network feed loads. Only the feed itself fades in after data arrives.
     */
    JSONArray flatten(JSONArray groups){return board.flatten(groups);}
    void addVideo(JSONObject item,String key,JSONArray group,int index){
        videoCards.add(item,key,group,index);
    }
    private void addVideo(final JSONObject item,String key,Runnable customAction){
        videoCards.add(item,key,customAction);
    }
    private void addVideo(final JSONObject item,String key,Runnable customAction,Runnable customDownload){
        videoCards.add(item,key,customAction,customDownload);
    }
    void addVideo(final JSONObject item,String key,Runnable customAction,Runnable customDownload,Runnable customAudio){
        videoCards.add(item,key,customAction,customDownload,customAudio);
    }
    private void refreshResumeChips(){
        videoCards.refreshResumeChips();
    }
    private void startOfflineDownload(String url,String title,String date){
        videoCards.download(url,title,date);
    }
    private void startOfflineDownload(String url,String title,String date,String thumbnail){
        videoCards.download(url,title,date,thumbnail);
    }
    private void startOfflineDownload(String url,String title,String date,String thumbnail,String content,String alternate){
        videoCards.download(url,title,date,thumbnail,content,alternate);
    }
    void startOfflineDownload(String url,String title,String date,String thumbnail,String content,String alternate,boolean audio){
        videoCards.download(url,title,date,thumbnail,content,alternate,audio);
    }
    private void refreshDownloadButtons(){
        videoCards.refreshDownloads();
    }

    static final String CTS_LIVE_URL="https://video.cdn.cts.tv/index.m3u8";
    static final String CTS_LIVE_TITLE="CTS 기독교TV";

    static boolean hasTvEngine(){
        try { Class.forName("yonsei_church.yonsei.tv.view.playback.activity.PlaybackActivity",false,MobileHomeActivity.class.getClassLoader()); return true; }
        catch (ClassNotFoundException unavailable) { return false; }
    }
    String playbackActivityName(){
        if("tv".equals(AppSettings.get(this,AppSettings.PLAYBACK_ENGINE,"mobile")) && hasTvEngine())
            return "yonsei_church.yonsei.tv.view.playback.activity.PlaybackActivity";
        return "com.church.recordmod.MobilePlayerActivity";
    }
    void openStream(String url){openStream(url,null,null);}
    void openStream(String url,String title){openStream(url,title,null);}
    void openStream(String url,String title,String date){
        openStream(url,title,date,null,null,null);
    }
    void openStream(String url,String title,String date,String thumbnail,String identity,String alternate){
        openStream(url,title,date,thumbnail,identity,alternate,
            SermonPlaybackResume.key(identity,alternate,url,date));
    }
    void openStream(String url,String title,String date,String thumbnail,String identity,String alternate,
                            String resumeKey){
        try{
            Intent intent=new Intent(this,Class.forName(playbackActivityName()));
            intent.putExtra("bannerUrl",url);
            if(title!=null&&!title.isEmpty())intent.putExtra("session_title",title);
            if(date!=null&&!date.isEmpty())intent.putExtra("session_date",date);
            if(identity!=null)intent.putExtra("offline_id",identity);
            if(alternate!=null)intent.putExtra("offline_alt",alternate);
            if(resumeKey!=null&&!resumeKey.isEmpty())
                intent.putExtra(PlaybackSessionService.EXTRA_RESUME_KEY,resumeKey);
            if(thumbnail!=null)intent.putExtra("offline_thumbnail",thumbnail);
            // Mobile player now lives in the same Android task as Home:
            // no NEW_TASK jump, and system Back can reveal the catalog.
            LogosMotion.start(this,intent);
            // Changing to the legacy TV player is a user-selected engine
            // switch, not lifecycle navigation. Avoid two audio sources.
            if("tv".equals(AppSettings.get(this,AppSettings.PLAYBACK_ENGINE,"mobile")))
                PlaybackSessionService.command(this,PlaybackSessionService.ACTION_STOP);
        }catch(Exception e){Toast.makeText(this,"영상 재생 오류",Toast.LENGTH_LONG).show();}
    }
    public static final class StandaloneItem implements Serializable {
        private static final long serialVersionUID=1L;
        public String date,nextseq,nexttitle,nexturl,seq,thumbnail,title,url;
        public String getUrl(){return url;}
        public String getTitle(){return title;}
        public String getDate(){return date;}
        public String getSeq(){return seq;}
        public String getThumbnail(){return thumbnail;}
        public String getNexturl(){return nexturl;}
        public String getNexttitle(){return nexttitle;}
        public String getNextseq(){return nextseq;}
    }
    static Intent videoIntent(Context context,Class<?> player,JSONObject data,String key,String group,int index)
            throws ReflectiveOperationException{
        Class<?> cl;
        try { cl=Class.forName("yonsei_church.yonsei.tv.api.vo.VideoItem"); }
        catch (ClassNotFoundException standalone) { cl=StandaloneItem.class; }
        Object obj=cl.newInstance();
        String[] names={"date","nextseq","nexttitle","nexturl","seq","thumbnail","title","url"};
        for(String name:names){
            try{
                Field f=cl.getDeclaredField(name);
                f.setAccessible(true);
                if(f.getType()==String.class)f.set(obj,data.optString(name,""));
            }catch(NoSuchFieldException ignored){}
        }
        Intent intent=new Intent(context,player);
        intent.putExtra("Video",(Serializable)obj);
        intent.putExtra("offline_id",data.optString("offline_id",""));
        intent.putExtra("offline_title",data.optString("title",""));
        intent.putExtra("offline_alt",data.optString("offline_alt",""));
        intent.putExtra("offline_thumbnail",data.optString("thumbnail",""));
        intent.putExtra("session_date",data.optString("offline_date",data.optString("date","")));
        intent.putExtra("play_key",key);
        if(player==MobilePlayerActivity.class){
            // ponytail: keep one response group in the Intent within Android's transaction limit.
            if(group!=null&&group.length()<=64*1024)intent.putExtra("replay_group",group).putExtra("replay_index",index);
            intent.putExtra("replay_next_url",data.optString("nexturl",""));
            intent.putExtra("replay_next_title",data.optString("nexttitle",""));
            intent.putExtra("replay_next_seq",data.optString("nextseq",""));
        }
        return intent;
    }
    void openListedVideo(JSONObject data,String key,JSONArray group,int index){
        openVideo(data,key,group,index);
    }
    private void openVideo(JSONObject data,String key,JSONArray group,int index){
        try{
            Class<?> player=Class.forName(playbackActivityName());
            Intent intent=videoIntent(this,player,data,key,player==MobilePlayerActivity.class?group.toString():null,index);
            // Mobile player now lives in the same Android task as Home:
            // no NEW_TASK jump, and system Back can reveal the catalog.
            LogosMotion.start(this,intent);
            // Changing to the legacy TV player is a user-selected engine
            // switch, not lifecycle navigation. Avoid two audio sources.
            if("tv".equals(AppSettings.get(this,AppSettings.PLAYBACK_ENGINE,"mobile")))
                PlaybackSessionService.command(this,PlaybackSessionService.ACTION_STOP);
        }catch(Exception e){
            AppLog.e("LogosboxHome","Video did not open",e);
            Toast.makeText(this,"영상을 열지 못했어요. 다시 시도해 주세요.",Toast.LENGTH_LONG).show();
        }
    }
    void loadImage(ImageView image,String url,int targetPx){posters.load(image,url,targetPx);}
}
