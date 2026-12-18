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
        LinearLayout statusCard=AppleStyle.card(home);
        statusCard.setPadding(home.dp(16),home.dp(16),home.dp(16),home.dp(16));
        TextView tip=home.text("라이브 방송 상태를 확인하고 있어요.\n"+
            "자동 대기가 켜져 있으면 방송이 시작될 때 이 화면에서 바로 입장해요.",14,AppleStyle.INK,false);
        tip.setPadding(0,0,0,home.dp(14));
        statusCard.addView(tip);
        Button refresh=AppleStyle.button(home,"지금 방송 확인",true);
        statusCard.addView(refresh,home.verticalSpace(0,0));
        refresh.setOnClickListener(v->fetch());
        churchLive.addView(statusCard,home.verticalSpace(3,12));
        LinearLayout cts=home.menuGroup(home.homePage());
        LinearLayout ctsRow=home.row();
        ctsRow.setPadding(home.dp(16),home.dp(12),home.dp(12),home.dp(12));
        ctsRow.setMinimumHeight(home.dp(56));
        ctsRow.setClickable(true);
        ctsRow.setFocusable(true);
        ctsRow.setContentDescription(MobileHomeActivity.CTS_LIVE_TITLE+", 힐웨이즈 워십 · 화 21:00 본방 · 토 22:40 재방");
        AppleStyle.quietAction(ctsRow,false);
        android.widget.FrameLayout tile=new android.widget.FrameLayout(home);
        tile.setBackground(AppleStyle.rounded(home,AppleStyle.ICON_TILE_BG,11));
        android.widget.ImageView tileIcon=LogosIcons.image(home,LogosIcons.Icon.PLAY,AppleStyle.ICON_TILE_INK);
        tile.addView(tileIcon,new android.widget.FrameLayout.LayoutParams(home.dp(20),home.dp(20),android.view.Gravity.CENTER));
        LinearLayout.LayoutParams tileP=new LinearLayout.LayoutParams(home.dp(36),home.dp(36));
        tileP.setMarginEnd(home.dp(12));
        ctsRow.addView(tile,tileP);
        LinearLayout ctsText=home.column();
        TextView ctsTitle=home.text(MobileHomeActivity.CTS_LIVE_TITLE,15,AppleStyle.INK,true);
        TextView schedule=home.text("힐웨이즈 워십 · 화 21:00 본방 · 토 22:40 재방",12,AppleStyle.SECONDARY,false);
        schedule.setPadding(0,home.dp(2),0,0);
        ctsText.addView(ctsTitle);
        ctsText.addView(schedule);
        ctsRow.addView(ctsText,new LinearLayout.LayoutParams(0,-2,1));
        android.widget.ImageView ctsChevron=LogosIcons.image(home,LogosIcons.Icon.CHEVRON,AppleStyle.TERTIARY);
        LinearLayout.LayoutParams cp=new LinearLayout.LayoutParams(home.dp(20),home.dp(20));
        cp.leftMargin=home.dp(8);
        ctsRow.addView(ctsChevron,cp);
        ctsRow.setOnClickListener(v->play(MobileHomeActivity.CTS_LIVE_URL,""));
        cts.addView(ctsRow,new LinearLayout.LayoutParams(-1,-2));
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
            home.pageHeading(churchLive,"라이브 생방송",null);
            LinearLayout card=AppleStyle.card(home);
            card.setPadding(home.dp(16),home.dp(16),home.dp(16),home.dp(16));
            TextView badge=home.text("● 방송 중",12,AppleStyle.ACCENT,true);
            badge.setPadding(home.dp(10),home.dp(4),home.dp(10),home.dp(4));
            badge.setBackground(AppleStyle.softAccentBackground(home,999));
            card.addView(badge,new LinearLayout.LayoutParams(-2,-2));
            TextView stateTitle=home.text("지금 생방송 진행 중",18,AppleStyle.INK,true);
            stateTitle.setPadding(0,home.dp(10),0,home.dp(14));
            card.addView(stateTitle);
            Button ready=AppleStyle.button(home,"라이브 시청",true);
            LogosIcons.start(ready,LogosIcons.Icon.PLAY);
            ready.setOnClickListener(v->play(stream,live.optString("finishTime","")));
            card.addView(ready,home.verticalSpace(0,0));
            churchLive.addView(card,home.verticalSpace(3,12));
            if(AppSettings.enabled(home,AppSettings.LIVE_WAIT)&&home.isForeground()&&!liveOpened&&
                    !PlaybackSessionService.hasSession()){
                liveOpened=true;
                play(stream,live.optString("finishTime",""));
            }
        }else{
            home.pageHeading(churchLive,"라이브 생방송",null);
            LinearLayout card=AppleStyle.card(home);
            card.setPadding(home.dp(16),home.dp(16),home.dp(16),home.dp(16));
            TextView badge=home.text("방송 대기",12,AppleStyle.SECONDARY,true);
            badge.setPadding(home.dp(10),home.dp(4),home.dp(10),home.dp(4));
            badge.setBackground(home.bg(AppleStyle.CONTROL,999));
            card.addView(badge,new LinearLayout.LayoutParams(-2,-2));
            TextView stateTitle=home.text("지금은 방송 중이 아니에요",18,AppleStyle.INK,true);
            stateTitle.setPadding(0,home.dp(10),0,home.dp(4));
            card.addView(stateTitle);
            if(AppSettings.enabled(home,AppSettings.LIVE_WAIT)){
                TextView poll=home.text("이 화면을 열어 두면 방송이 시작될 때 자동으로 입장해요",12,AppleStyle.SECONDARY,false);
                poll.setPadding(0,0,0,home.dp(14));
                card.addView(poll);
            }else{
                stateTitle.setPadding(0,home.dp(10),0,home.dp(14));
            }
            Button recent=AppleStyle.button(home,"지난 예배 보기",true);
            recent.setOnClickListener(v->home.chooseScreen("sermons"));
            card.addView(recent,home.verticalSpace(0,0));
            churchLive.addView(card,home.verticalSpace(3,10));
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
            if(!AppSettings.enabled(home,AppSettings.LIVE_WAIT)){
                Button again=home.button("방송 다시 확인");
                churchLive.addView(again,home.verticalSpace(0,8));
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
