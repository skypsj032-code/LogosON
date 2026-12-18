package com.church.recordmod;

import android.content.Intent;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import org.json.JSONObject;

/** Live tab. The home activity only opens this screen and stops its timer. */
final class LiveScreen {
    private final MobileHomeActivity home;
    private boolean liveOpened;
    private boolean liveFetching;
    private String lastLiveState="";
    private LinearLayout churchLive;
    private final Runnable liveTimer=new Runnable(){
        @Override public void run(){
            if(!home.isForeground() || !"live".equals(home.screenMode()) || liveOpened)return;
            if(!AppSettings.enabled(home,AppSettings.LIVE_WAIT))return;
            fetch();
        }
    };
    LiveScreen(MobileHomeActivity home){ this.home=home; }
    void fetchIfWaiting(){ if(!liveOpened && !liveFetching) fetch(); }
    void stopPolling(){ home.uiHandler().removeCallbacks(liveTimer); }
    void reset(){
        liveOpened=false;
        liveFetching=false;
        lastLiveState="";
        stopPolling();
    }
    void show(){
        lastLiveState="";
        home.homePage().removeAllViews();
        churchLive=home.column();
        home.homePage().addView(churchLive,new LinearLayout.LayoutParams(-1,-2));
        home.pageHeading(churchLive,"라이브 생방송","방송 일정에 따라 서버가 영상을 열면 재생할 수 있어요",true);
        TextView tip=home.text("라이브 방송 상태를 확인하고 있어요.\n"+
            "자동 대기가 켜져 있으면 방송이 시작될 때 이 화면에서 바로 입장해요.",15,AppleStyle.INK,false);
        tip.setPadding(home.dp(16),home.dp(16),home.dp(16),home.dp(16));
        tip.setBackground(AppleStyle.cardBackground(home));
        AppleStyle.styleCardElevation(tip);
        churchLive.addView(tip,home.verticalSpace(3,12));
        Button refresh=AppleStyle.button(home,"지금 방송 확인",true);
        churchLive.addView(refresh,home.verticalSpace(0,10));
        refresh.setOnClickListener(v->fetch());
        LinearLayout cts=home.menuGroup(home.homePage());
        home.addMenuAction(cts,MobileHomeActivity.CTS_LIVE_TITLE,LogosIcons.Icon.PLAY,
            ()->play(MobileHomeActivity.CTS_LIVE_URL,""));
        TextView schedule=home.text("힐웨이즈 워십 · 화 21:00 본방 · 토 22:40 재방",13,AppleStyle.SECONDARY,false);
        schedule.setPadding(home.dp(14),0,home.dp(14),home.dp(12));
        cts.addView(schedule,new LinearLayout.LayoutParams(-1,-2));
        fetch();
    }
    private void fetch(){
        if(!"live".equals(home.screenMode())||liveOpened||liveFetching)return;
        liveFetching=true;
        final int job=home.pageGeneration();
        home.pageWorkers().execute(()->{
            String data=null;String message=null;
            try{data=home.request("liveurl.php?userid="+home.encoded(home.accountId()));}
            catch(Exception failure){message=failure.getMessage();}
            final String raw=data,why=message;
            home.uiHandler().post(()->{
                if(home.isFinishing()||job!=home.pageGeneration()||!"live".equals(home.screenMode()))return;
                liveFetching=false;
                if(raw==null){
                    String failure="ERROR:"+why;
                    if(!failure.equals(lastLiveState)){
                        lastLiveState=failure;
                        churchLive.removeAllViews();
                        home.pageHeading(churchLive,"라이브 연결 상태","방송 상태를 확인할 수 없어요");
                        home.error(churchLive,"인터넷 연결을 확인한 뒤 다시 시도해 주세요.",()->show());
                    }
                }else{
                    try{handle(new JSONObject(raw));}
                    catch(Exception failure){
                        lastLiveState="";
                        churchLive.removeAllViews();
                        home.error(churchLive,"방송 정보를 읽지 못했어요. 다시 시도해 주세요.",this::fetch);
                    }
                }
                home.uiHandler().removeCallbacks(liveTimer);
                if(home.isForeground() && !"off".equals(AppSettings.get(home,AppSettings.LIVE_AUTO_RECORD,"off"))
                      && !liveOpened){
                    // Automatic recording only begins after stream is available.
                }
                if(home.isForeground()&&!"live".equals(home.screenMode())==false&&!liveOpened
                        &&AppSettings.enabled(home,AppSettings.LIVE_WAIT)){
                    home.uiHandler().postDelayed(liveTimer,AppSettings.pollMs(home));
                }
            });
        });
    }
    private void handle(JSONObject live){
        String flag=live.optString("liveflag","");
        String stream=live.optString("url","");
        String notice=live.optString("livebr","");
        boolean open="Y".equals(flag)&&(stream.startsWith("http://")||stream.startsWith("https://"));
        LiveBroadcastApi.publishWatchCheck(home,flag,open);
        String signature=flag+"|"+stream+"|"+notice;
        // Scheduled 20-second live checks must not redraw an unchanged
        // screen and restart its appearance animation on every poll.
        if(signature.equals(lastLiveState))return;
        lastLiveState=signature;
        churchLive.removeAllViews();
        if(open){
            home.pageHeading(churchLive,"방송 중",null);
            Button ready=AppleStyle.button(home,"라이브 시청",true);
            LogosIcons.start(ready,LogosIcons.Icon.PLAY);
            churchLive.addView(ready,home.verticalSpace(8,10));
            ready.setOnClickListener(v->play(stream,live.optString("finishTime","")));
            if(AppSettings.enabled(home,AppSettings.LIVE_WAIT)&&home.isForeground()&&!liveOpened&&
                    !PlaybackSessionService.hasSession()){
                liveOpened=true;
                play(stream,live.optString("finishTime",""));
            }
        }else{
            home.pageHeading(churchLive,"지금은 방송 중이 아니에요",null);
            Button recent=AppleStyle.button(home,"지난 예배 보기",true);
            recent.setOnClickListener(v->home.chooseScreen("sermons"));
            churchLive.addView(recent,home.verticalSpace(3,8));
            LinearLayout schedule=home.menuGroup(churchLive);
            home.addMenuAction(schedule,"생방송 일정",LogosIcons.Icon.PLAY,()->{
                home.prepareInternalNavigation();
                ChurchGuideActivity.openOfficial(home,"https://www.yonsei.or.kr/mc/include/live_schedule.html");
            });
            home.addMenuAction(schedule,"교회 예배 시간",LogosIcons.Icon.CALENDAR,()->home.openChurchGuide(ChurchGuideActivity.WORSHIP));
            if(!notice.trim().isEmpty()){
                home.addMenuAction(schedule,"방송 서버 안내",LogosIcons.Icon.CLOCK,()->
                    AppleStyle.dialogBuilder(home,"방송 서버 안내")
                    .setMessage(notice).setPositiveButton("닫기",null).show());
            }
            if(AppSettings.enabled(home,AppSettings.LIVE_WAIT)){
                TextView poll=AppleStyle.centerLabel(home,"이 화면을 열어 두면 방송이 시작될 때 자동으로 입장해요",12,AppleStyle.GUIDE_ON_CANVAS,false);
                poll.setPadding(home.dp(16),0,home.dp(16),0);
                churchLive.addView(poll,home.verticalSpace(2,6));
            }else{
                Button again=home.button("방송 다시 확인");
                churchLive.addView(again,home.verticalSpace(3,8));
                again.setOnClickListener(v->fetch());
            }
        }
    }
    void play(String url,String time){
        try{
            Intent intent=new Intent(home,Class.forName(home.playbackActivityName()));
            intent.putExtra("liveUrl",url);
            intent.putExtra("liveTime",time);
            // Mobile player now lives in the same Android task as Home:
            // no NEW_TASK jump, and system Back can reveal the catalog.
            LogosMotion.start(home,intent);
            // Changing to the legacy TV player is a user-selected engine
            // switch, not lifecycle navigation. Avoid two audio sources.
            if("tv".equals(AppSettings.get(home,AppSettings.PLAYBACK_ENGINE,"mobile")))
                PlaybackSessionService.command(home,PlaybackSessionService.ACTION_STOP);
        }catch(Exception e){
            AppLog.e("LogosboxHome","Live player did not open",e);
            Toast.makeText(home,"방송을 열지 못했어요. 다시 시도해 주세요.",Toast.LENGTH_LONG).show();
        }
    }
}
