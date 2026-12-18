package com.church.recordmod;

import android.app.AlertDialog;
import android.content.Intent;
import android.graphics.Rect;
import android.content.res.Configuration;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import org.json.JSONArray;
import org.json.JSONObject;

/** Home cards: editor, church news, live preview, and the video feed. */
final class HomeBoard {
    private static final String HOME_NEWS_OPTION="home_news_preview";
    private static final int[] HOME_NEWS_COUNTS={0,3,5,10,15,20};
    private static final int HOME_EDIT_HOLD_MS=3000;
    private final MobileHomeActivity home;
    private volatile int homeNewsRequest=0;
    private final android.util.LruCache<String,HomeNewsSummary> homeNewsSummaries=new android.util.LruCache<>(90);
    private java.util.List<HomeLayout.Card> homeCards=java.util.Collections.emptyList();
    private LinearLayout homeSearchBar,homeSearchHistory;
    private boolean homeEditing;
    private final java.util.Map<HomeLayout.Card,HomeTile> homeTiles=new java.util.EnumMap<>(HomeLayout.Card.class);
    private HomeCardDrag homeDrag;
    private HomeTile draggedTile;
    private TextView dragLabel;
    private View dropLine;
    private final int[] homeScreenLocation=new int[2];
    private float dragStartY,dragY;
    private boolean homeDragMoved;
    private final Runnable scrollHomeDrag=this::scrollDuringHomeDrag;
    private TextView quickRecordStatus;
    private LinearLayout quickRecordFinish;
    private Button quickRecordStop,quickRecordDiscard;
    private boolean quickRecordChecking;
    private HomeLivePreview homeLivePreview;
    private LiveBroadcastApi.LiveInfo homeLiveInfo;
    private Runnable homeLiveCheck;
    private boolean homeLiveChecking;
    private final Rect homeLiveVisibleArea=new Rect();
    private final Runnable homeLiveAfterScroll=this::syncHomeLivePreview;
    HomeBoard(MobileHomeActivity home){this.home=home;}
    boolean editing(){return homeEditing;}
    LinearLayout searchHistory(){return homeSearchHistory;}
    java.util.List<HomeLayout.Card> cards(){return homeCards;}
    void stopEditingQuietly(){homeEditing=false;}
    boolean onTouch(MotionEvent event){return homeDrag!=null&&homeDrag.onTouchEvent(event);}
    void cancelDrag(){if(homeDrag!=null)homeDrag.cancel();}
    void scheduleLiveSync(ScrollView target){
        if(target==home.activeScroll()&&homeLivePreview!=null){
            home.uiHandler().removeCallbacks(homeLiveAfterScroll);
            home.uiHandler().postDelayed(homeLiveAfterScroll,280);
        }
    }
    void paintRecording(){
        if(quickRecordStatus==null)return;
        String state=RecordingService.publicStatus();
        boolean active=RecordingService.activeNow;
        if(quickRecordStop!=null){
            quickRecordFinish.setVisibility(active?View.VISIBLE:View.GONE);
            boolean saving=active&&RecordingService.finishingNow;
            quickRecordStop.setEnabled(active&&!saving);
            quickRecordStop.setText(saving?RecordingService.finishingLabel():"중지·저장");
            quickRecordDiscard.setVisibility(saving?View.GONE:View.VISIBLE);
        }
        boolean pending=!active&&RecordingNames.hasPending(home);
        if(pending&&!quickRecordChecking){
            quickRecordStatus.setText("");
        }else if(state!=null && !state.isEmpty()){
            quickRecordStatus.setText((active?"":"최근 저장 상태 · ")+state);
            quickRecordStatus.setTextColor(active?AppleStyle.ACCENT:AppleStyle.SECONDARY);
        }else if(!quickRecordChecking){
            quickRecordStatus.setText("");
        }
        quickRecordStatus.setVisibility(quickRecordStatus.length()>0?View.VISIBLE:View.GONE);
    }
    void prepare(){
        android.content.SharedPreferences options=AppSettings.prefs(home);
        String savedLayout=options.getString(HomeLayout.PREF,null);
        homeCards=HomeLayout.read(savedLayout);
        if(!options.getBoolean(HomeLayout.LIVE_AND_NEWS_INTRODUCED,false)){
            android.content.SharedPreferences.Editor migration=options.edit()
                .putBoolean(HomeLayout.LIVE_AND_NEWS_INTRODUCED,true);
            if(savedLayout!=null){
                HomeLayout.addLiveAndNews(homeCards);
                migration.putString(HomeLayout.PREF,HomeLayout.write(homeCards));
            }
            if(options.getInt(HOME_NEWS_OPTION,3)==0) migration.putInt(HOME_NEWS_OPTION,3);
            migration.apply();
        }
        homeDrag=new HomeCardDrag(home,new HomeCardDrag.Host(){
            @Override public HomeLayout.Card cardAt(float x,float y){return homeCardAt(x,y);}
            @Override public boolean emptyHomeAt(float x,float y){
                return homeCards.isEmpty()&&!homeEditing&&isHomeTouch(x,y);
            }
            @Override public int pressDelayMillis(){
                return homeEditing?android.view.ViewConfiguration.getLongPressTimeout():HOME_EDIT_HOLD_MS;
            }
            @Override public void showHold(HomeLayout.Card card,int remainingMillis){
                HomeTile tile=homeTiles.get(card);
                if(!homeEditing&&tile!=null)tile.showHold(remainingMillis);
            }
            @Override public void clearHold(HomeLayout.Card card){
                HomeTile tile=homeTiles.get(card);
                if(tile!=null)tile.clearHold();
            }
            @Override public void begin(HomeLayout.Card card,MotionEvent cancel){beginHomeDrag(card,cancel);}
            @Override public void update(HomeLayout.Card card,float x,float y){updateHomeDrag(y);}
            @Override public void end(HomeLayout.Card card,float x,float y,boolean commit){endHomeDrag(card,y,commit);}
        });
    }

    final class HomeTile extends LinearLayout {
        final HomeLayout.Card card;
        final LinearLayout body, editor, tools;
        final View up, down, dragHandle;
        private final android.graphics.Paint holdPaint=new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
        private android.animation.ValueAnimator holdAnimator;
        private float holdProgress;

        HomeTile(HomeLayout.Card card){
            super(home);
            this.card=card;
            setOrientation(VERTICAL);
            editor=home.column();
            tools=home.row();
            View remove=homeEditorAction(LogosIcons.Icon.CLOSE,card.title+" 홈에서 빼기",()->removeHomeCard(card));
            ((ImageView)remove).setImageTintList(android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT));
            tools.addView(remove);
            TextView label=home.text(card.title,15,AppleStyle.INK,true);
            LogosIcons.start(label,LogosIcons.Icon.DRAG);
            label.setMinimumHeight(home.dp(48));
            label.setGravity(Gravity.CENTER_VERTICAL);
            label.setContentDescription(card.title+" · 길게 눌러 이동");
            dragHandle=label;
            label.setMaxLines(2);
            label.setEllipsize(TextUtils.TruncateAt.END);
            tools.addView(label,new LinearLayout.LayoutParams(0,-2,1));
            up=homeEditorAction(LogosIcons.Icon.DOWN,card.title+" 위로 이동",()->moveHomeCard(card,homeCards.indexOf(card)-1));
            up.setRotation(180);
            down=homeEditorAction(LogosIcons.Icon.DOWN,card.title+" 아래로 이동",()->moveHomeCard(card,homeCards.indexOf(card)+1));
            tools.addView(up);
            tools.addView(down);
            editor.addView(tools,new LinearLayout.LayoutParams(-1,-2));
            addView(editor,new LinearLayout.LayoutParams(-1,-2));
            body=home.column();
            addView(body,new LinearLayout.LayoutParams(-1,-2));
        }

        void showHold(int remainingMillis){
            clearHold();
            holdPaint.setColor(AppleStyle.ACCENT);
            holdAnimator=android.animation.ValueAnimator.ofFloat(0f,1f);
            holdAnimator.setDuration(remainingMillis);
            holdAnimator.setInterpolator(new android.view.animation.LinearInterpolator());
            holdAnimator.addUpdateListener(animation->{
                holdProgress=(float)animation.getAnimatedValue();
                invalidate();
            });
            holdAnimator.start();
        }

        void clearHold(){
            if(holdAnimator==null)return;
            holdAnimator.cancel();
            holdAnimator=null;
            holdProgress=0;
            invalidate();
        }

        @Override protected void dispatchDraw(android.graphics.Canvas canvas){
            super.dispatchDraw(canvas);
            if(holdProgress<=0)return;
            float inset=home.dp(12), bottom=getHeight()-home.dp(3);
            canvas.drawRoundRect(inset,bottom-home.dp(3),inset+(getWidth()-2*inset)*holdProgress,
                bottom,home.dp(2),home.dp(2),holdPaint);
        }

        void showControls(int index){
            editor.setVisibility(homeEditing?View.VISIBLE:View.GONE);
            if(homeEditing&&body.hasFocus())body.clearFocus();
            body.setVisibility(homeEditing?View.GONE:View.VISIBLE);
            up.setEnabled(index>0);
            down.setEnabled(index<homeCards.size()-1);
            setBackground(homeEditing?AppleStyle.cardBackground(home):null);
            if(homeEditing)AppleStyle.styleCardElevation(this);else setElevation(0f);
            setClipToOutline(homeEditing);
        }
    }


    void setHomeEditing(boolean editing){
        if(!"home".equals(home.screenMode())||homeEditing==editing)return;
        if(!editing&&homeDrag!=null)homeDrag.cancel();
        View anchor=visibleHomeTile();
        homeEditing=editing;
        home.updateHomeEditHeader();
        arrangeHomeCards(anchor);
        syncHomeLivePreview();
        if(!editing)home.refreshHomeOnReconnect();
    }

    void showHomeCardChoices(){
        java.util.List<HomeLayout.Card> available=new java.util.ArrayList<>(java.util.Arrays.asList(HomeLayout.Card.values()));
        available.removeAll(homeCards);
        String[] labels=new String[available.size()];
        for(int i=0;i<labels.length;i++)labels[i]=available.get(i).title;
        AppleStyle.dialogBuilder(home,"카드 추가").setItems(labels,(dialog,which)->{
            HomeLayout.Card card=available.get(which);
            java.util.Map<ChurchGuideData.NewsTopic,LinearLayout> topics=new java.util.EnumMap<>(ChurchGuideData.NewsTopic.class);
            ChurchGuideData.Archive archive=new ChurchGuideData.Archive(ChurchGuideData::news);
            home.invalidateHomeCache();
            homeCards.add(card);
            HomeTile tile=buildHomeTile(card,archive,topics);
            saveHomeCards();
            arrangeHomeCards(null);
            if(!topics.isEmpty())loadHomeNewsTopics(archive,topics);
            home.activeScroll().post(()->{if(homeEditing)home.activeScroll().smoothScrollTo(0,tile.getTop());});
        }).setNegativeButton("닫기",null).show();
    }

    View homeEditorAction(LogosIcons.Icon icon,String label,Runnable action){
        View button=LogosIcons.button(home,icon,label);
        AppleStyle.quietAction(button,false);
        button.setLayoutParams(new LinearLayout.LayoutParams(home.dp(48),home.dp(48)));
        button.setOnClickListener(v->action.run());
        return button;
    }

    void removeHomeCard(HomeLayout.Card card){
        if(!homeCards.remove(card))return;
        home.invalidateHomeCache();
        HomeTile removed=homeTiles.remove(card);
        if(removed!=null&&removed.getParent() instanceof ViewGroup)
            ((ViewGroup)removed.getParent()).removeView(removed);
        if(card==HomeLayout.Card.LIVE){
            clearHomeLive();
            quickRecordStatus=null;
            quickRecordStop=null;
            quickRecordDiscard=null;
            quickRecordFinish=null;
        }
        saveHomeCards();
        arrangeHomeCards(null);
    }

    void moveHomeCard(HomeLayout.Card card,int position){
        if(!HomeLayout.move(homeCards,card,position))return;
        home.invalidateHomeCache();
        saveHomeCards();
        arrangeHomeCards(null);
    }

    void saveHomeCards(){
        AppSettings.prefs(home).edit().putString(HomeLayout.PREF,HomeLayout.write(homeCards)).apply();
        home.updateHomeEditHeader();
    }

    int screenY(View view){
        view.getLocationOnScreen(homeScreenLocation);
        return homeScreenLocation[1];
    }

    View visibleHomeTile(){
        int y=screenY(home.activeScroll());
        for(HomeLayout.Card card:homeCards){
            HomeTile tile=homeTiles.get(card);
            if(tile!=null&&tile.isAttachedToWindow()&&screenY(tile)+tile.getHeight()>y)return tile;
        }
        return null;
    }

    boolean isHomeTouch(float x,float y){
        if(!"home".equals(home.screenMode())||home.isFinishing()||home.activeScroll()==null)return false;
        if(homeCards.isEmpty()&&homeSearchBar!=null&&homeSearchBar.isShown()){
            homeSearchBar.getLocationOnScreen(homeScreenLocation);
            int left=homeScreenLocation[0],top=homeScreenLocation[1];
            if(x>=left&&x<left+homeSearchBar.getWidth()&&y>=top&&y<top+homeSearchBar.getHeight())return false;
        }
        home.activeScroll().getLocationOnScreen(homeScreenLocation);
        int left=homeScreenLocation[0],top=homeScreenLocation[1];
        return x>=left&&x<left+home.activeScroll().getWidth()&&y>=top&&y<top+home.activeScroll().getHeight();
    }

    private HomeLayout.Card homeCardAt(float x,float y){
        if(!isHomeTouch(x,y))return null;
        if(!homeEditing&&homeLivePreview!=null&&homeLivePreview.isShown()){
            homeLivePreview.getLocationOnScreen(homeScreenLocation);
            int left=homeScreenLocation[0],top=homeScreenLocation[1];
            if(x>=left&&x<left+homeLivePreview.getWidth()&&y>=top&&y<top+homeLivePreview.getHeight())
                return null;
        }
        for(HomeLayout.Card card:homeCards){
            HomeTile tile=homeTiles.get(card);
            if(tile==null||!tile.isAttachedToWindow())continue;
            View handle=homeEditing?tile.dragHandle:tile.body;
            handle.getLocationOnScreen(homeScreenLocation);
            int left=homeScreenLocation[0],top=homeScreenLocation[1];
            if(x>=left&&x<left+handle.getWidth()&&y>=top&&y<top+handle.getHeight())return card;
        }
        return null;
    }

    void beginHomeDrag(HomeLayout.Card card,MotionEvent cancel){
        home.dispatchSuperTouch(cancel);
        if(card==null){
            setHomeEditing(true);
            home.homePage().performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS);
            return;
        }
        HomeTile tile=homeTiles.get(card);
        if(tile==null)return;
        if(!homeEditing){
            homeEditing=true;
            home.updateHomeEditHeader();
            arrangeHomeCards(tile);
            syncHomeLivePreview();
        }
        draggedTile=tile;
        dragY=dragStartY=cancel.getRawY();
        homeDragMoved=false;
        tile.setAlpha(.46f);
        tile.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS);
        dropLine=new View(home);
        dropLine.setBackground(home.bg(AppleStyle.ACCENT,2));
        dropLine.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        dropLine.setVisibility(View.INVISIBLE);
        FrameLayout.LayoutParams line=new FrameLayout.LayoutParams(-1,home.dp(3));
        line.leftMargin=home.dp(16);line.rightMargin=home.dp(16);
        home.stage().addView(dropLine,line);
        dragLabel=home.text(card.title,14,AppleStyle.INK,true);
        dragLabel.setPadding(home.dp(15),0,home.dp(15),0);
        dragLabel.setGravity(Gravity.CENTER_VERTICAL);
        dragLabel.setSingleLine(true);
        dragLabel.setEllipsize(TextUtils.TruncateAt.END);
        dragLabel.setMaxWidth(Math.max(home.dp(100),home.stage().getWidth()-home.dp(55)));
        dragLabel.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        dragLabel.setBackground(AppleStyle.bordered(home,AppleStyle.SURFACE,12));
        dragLabel.setElevation(home.dp(7));
        FrameLayout.LayoutParams label=new FrameLayout.LayoutParams(-2,home.dp(42));
        label.leftMargin=home.dp(26);
        home.stage().addView(dragLabel,label);
        positionHomeDrag();
    }

    void updateHomeDrag(float y){
        if(draggedTile==null)return;
        dragY=y;
        homeDragMoved|=Math.abs(dragY-dragStartY)>home.dp(8);
        positionHomeDrag();
        home.uiHandler().removeCallbacks(scrollHomeDrag);
        if(homeDragMoved)home.uiHandler().post(scrollHomeDrag);
    }

    int homeDropIndex(boolean show){
        int position=0;
        int boundary=screenY(draggedTile);
        for(HomeLayout.Card card:homeCards){
            HomeTile tile=homeTiles.get(card);
            if(tile==null||tile==draggedTile)continue;
            int top=screenY(tile);
            if(dragY<top+tile.getHeight()/2f){
                boundary=top;
                break;
            }
            boundary=top+tile.getHeight();
            position++;
        }
        if(show){
            int y=boundary-screenY(home.stage());
            dropLine.setTranslationY(y-home.dp(1));
            dropLine.setVisibility(homeDragMoved&&position!=homeCards.indexOf(draggedTile.card)&&y>=0&&
                y<=home.stage().getHeight()?View.VISIBLE:View.INVISIBLE);
        }
        return position;
    }

    void positionHomeDrag(){
        float y=dragY-screenY(home.stage())-home.dp(50);
        dragLabel.setTranslationY(Math.max(0,Math.min(y,home.stage().getHeight()-home.dp(42))));
        homeDropIndex(true);
    }

    void scrollDuringHomeDrag(){
        if(draggedTile==null)return;
        int top=screenY(home.activeScroll()),edge=home.dp(48);
        int speed=dragY<top+edge?-home.dp(11):dragY>top+home.activeScroll().getHeight()-edge?home.dp(11):0;
        if(speed==0)return;
        int old=home.activeScroll().getScrollY();
        home.activeScroll().scrollBy(0,speed);
        if(home.activeScroll().getScrollY()!=old){
            positionHomeDrag();
            home.uiHandler().postDelayed(scrollHomeDrag,16);
        }
    }

    void endHomeDrag(HomeLayout.Card card,float y,boolean commit){
        if(draggedTile==null)return;
        home.uiHandler().removeCallbacks(scrollHomeDrag);
        dragY=y;
        int position=commit&&(homeDragMoved||Math.abs(y-dragStartY)>home.dp(8))?homeDropIndex(false):-1;
        draggedTile.setAlpha(1f);
        draggedTile=null;
        home.stage().removeView(dragLabel);
        home.stage().removeView(dropLine);
        dragLabel=null;
        dropLine=null;
        if(position>=0)moveHomeCard(card,position);
    }

    void renderHomeLiveCard(LinearLayout parent){
        LinearLayout card=home.column();
        card.setPadding(home.dp(16),home.dp(14),home.dp(16),home.dp(14));
        card.setBackground(AppleStyle.cardBackground(home));
        AppleStyle.styleCardElevation(card);
        card.setClipToOutline(true);
        LinearLayout heading=home.row();
        TextView title=home.text("라이브 예배",17,AppleStyle.INK,true);
        heading.addView(title,new LinearLayout.LayoutParams(0,-2,1));
        TextView signal=home.text("상태 확인 중",12,AppleStyle.SECONDARY,true);
        signal.setPadding(home.dp(10),home.dp(4),home.dp(10),home.dp(4));
        signal.setBackground(home.bg(AppleStyle.CONTROL,999));
        heading.addView(signal);
        card.addView(heading);
        TextView description=home.text("",13,AppleStyle.SECONDARY,false);
        description.setVisibility(View.GONE);
        description.setPadding(0,home.dp(5),0,0);
        card.addView(description);
        HomeLivePreview preview=new HomeLivePreview(home);
        homeLivePreview=preview;
        preview.setVisibility(View.GONE);
        preview.setOnClickListener(v->{
            String url=homeLiveInfo==null?null:homeLiveInfo.url;
            if(url!=null)home.live.play(url,"");
        });
        card.addView(preview,home.verticalSpace(10,0));
        Button watch=AppleStyle.button(home,"라이브 화면 열기",false);
        AppleStyle.secondaryButton(watch);
        watch.setOnClickListener(v->home.choose("live"));
        card.addView(watch,home.verticalSpace(10,0));
        card.addView(AppleStyle.divider(home),home.verticalSpace(12,10));
        LinearLayout recordButtons=home.row();
        Button record=quick(recordButtons,"녹화",LogosIcons.Icon.RECORD,true,()->quickRecord(false));
        record.setContentDescription("라이브 녹화");
        Button audio=quick(recordButtons,"녹음",LogosIcons.Icon.MIC,true,()->quickRecord(true));
        audio.setContentDescription("라이브 녹음");
        Button schedule=quick(recordButtons,"예약",LogosIcons.Icon.CALENDAR,false,()->
            LogosMotion.start(home,new Intent(home,RecordingScheduleActivity.class)));
        schedule.setContentDescription("녹화 예약");
        card.addView(recordButtons,new LinearLayout.LayoutParams(-1,-2));
        TextView recordStatus=home.text(RecordingService.activeNow?
            RecordingService.publicStatus():"",12,AppleStyle.SECONDARY,false);
        recordStatus.setVisibility(recordStatus.length()>0?View.VISIBLE:View.GONE);
        recordStatus.setPadding(0,home.dp(6),0,0);
        quickRecordStatus=recordStatus;
        card.addView(recordStatus);
        LinearLayout finish=home.row();
        finish.setVisibility(RecordingService.activeNow?View.VISIBLE:View.GONE);
        Button stop=AppleStyle.button(home,"중지·저장",true);
        stop.setOnClickListener(v->{
            if(RecordingDiscardActivity.request(home,RecordingService.captureToken(),false))stop.setEnabled(false);
        });
        finish.addView(stop,new LinearLayout.LayoutParams(0,-2,1));
        Button discard=AppleStyle.button(home,RecordingDiscardActivity.LABEL,false);
        AppleStyle.quietAction(discard,true);
        discard.setTextSize(13);
        discard.setPadding(home.dp(5),0,home.dp(5),0);
        discard.setOnClickListener(v->RecordingDiscardActivity.confirm(home,RecordingService.captureToken()));
        LinearLayout.LayoutParams discardSize=new LinearLayout.LayoutParams(0,-2,1);
        discardSize.setMarginStart(home.dp(8));
        finish.addView(discard,discardSize);
        quickRecordStop=stop;
        quickRecordDiscard=discard;
        quickRecordFinish=finish;
        card.addView(finish,home.verticalSpace(8,2));
        parent.addView(card,home.verticalSpace(0,14));
        homeLiveCheck=()->{
            if(!home.isForeground()||!"home".equals(home.screenMode())||preview!=homeLivePreview||homeLiveChecking||home.isFinishing())return;
            homeLiveChecking=true;
            home.pageWorkers().execute(()->{
                LiveBroadcastApi.LiveInfo result=null;
                try{result=LiveBroadcastApi.current(home);}catch(Exception ignored){AppLog.w("LogosboxHome","live info failed",ignored);}
                LiveBroadcastApi.LiveInfo live=result;
                home.uiHandler().post(()->{
                    if(preview!=homeLivePreview)return;
                    homeLiveChecking=false;
                    if(!home.isForeground()||!"home".equals(home.screenMode())||home.isFinishing())return;
                    homeLiveInfo=live;
                    boolean open=live!=null&&live.open;
                    signal.setText(open?"● 방송 중":live==null?"상태 미확인":"방송 대기");
                    signal.setTextColor(open?AppleStyle.ACCENT:AppleStyle.SECONDARY);
                    if(open){
                        signal.setBackground(AppleStyle.softAccentBackground(home,999));
                    }else{
                        signal.setBackground(home.bg(AppleStyle.CONTROL,999));
                    }
                    description.setText(live==null?"방송 연결을 확인해 주세요.":"지금 진행 중인 예배 방송이 없어요.");
                    description.setVisibility(open?View.GONE:View.VISIBLE);
                    preview.setVisibility(open?View.VISIBLE:View.GONE);
                    watch.setVisibility(open?View.GONE:View.VISIBLE);
                    watch.setText("라이브 상태 확인");
                    record.setVisibility(View.VISIBLE);
                    audio.setVisibility(View.VISIBLE);
                    schedule.setText("예약");
                    preview.post(()->{
                        if(preview!=homeLivePreview)return;
                        syncHomeLivePreview();
                        preview.retry();
                    });
                    home.uiHandler().postDelayed(homeLiveCheck,AppSettings.pollMs(home));
                });
            });
        };
        resumeHomeLive();
    }
    void resumeHomeLive(){
        if(!home.isForeground()||!"home".equals(home.screenMode())||homeLiveCheck==null)return;
        home.uiHandler().removeCallbacks(homeLiveCheck);
        home.uiHandler().post(homeLiveCheck);
    }
    void syncHomeLivePreview(){
        HomeLivePreview preview=homeLivePreview;
        if(preview==null)return;
        String stream=homeLiveInfo!=null&&homeLiveInfo.open?homeLiveInfo.url:null;
        boolean visible=stream!=null&&home.isForeground()&&"home".equals(home.screenMode())&&!homeEditing&&!home.pipHidden()&&preview.isShown()&&
            preview.getGlobalVisibleRect(homeLiveVisibleArea)&&
            homeLiveVisibleArea.height()>=preview.getHeight()/2;
        preview.setStream(stream,visible);
    }
    void pauseHomeLive(){
        home.uiHandler().removeCallbacks(homeLiveAfterScroll);
        if(homeLiveCheck!=null)home.uiHandler().removeCallbacks(homeLiveCheck);
        if(homeLivePreview!=null)homeLivePreview.setStream(null,false);
    }
    void clearHomeLive(){
        pauseHomeLive();
        homeLivePreview=null;
        homeLiveInfo=null;
        homeLiveCheck=null;
        homeLiveChecking=false;
    }
    LinearLayout createHomeSearchBar(){
        LinearLayout block=home.column();
        block.setContentDescription("홈 영상 검색");
        LinearLayout search=home.row();
        EditText field=home.videoSearch.videoSearchField("설교 제목 검색","");
        home.homeSearchField=field;
        LogosIcons.start(field,LogosIcons.Icon.SEARCH);
        android.graphics.drawable.Drawable searchIcon=field.getCompoundDrawablesRelative()[0];
        if(searchIcon!=null)searchIcon.mutate().setTint(AppleStyle.TERTIARY);
        search.addView(field,new LinearLayout.LayoutParams(0,home.dp(46),1));
        home.videoSearch.addVideoSearchSubmit(search,field);
        block.addView(search,new LinearLayout.LayoutParams(-1,-2));
        homeSearchHistory=home.videoSearch.addRecentSearches(block,field);
        home.syncSearchHistoryPanels();
        return block;
    }
    void homeBulletinCard(LinearLayout church,String label){
        LinearLayout item=home.addMenuAction(church,label,LogosIcons.Icon.DOCUMENT,
            ()->home.openChurchGuide(ChurchGuideActivity.BULLETINS));
        TextView date=home.text("",13,AppleStyle.SECONDARY,false);
        date.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        date.setVisibility(View.GONE);
        Configuration config=home.getResources().getConfiguration();
        if(config.fontScale>=1.3f||config.screenWidthDp<360){
            TextView title=(TextView)item.getChildAt(0);
            item.removeView(title);
            LinearLayout copy=home.column();
            copy.addView(title,new LinearLayout.LayoutParams(-1,-2));
            date.setPaddingRelative(home.dp(26),0,home.dp(6),home.dp(5));
            copy.addView(date,new LinearLayout.LayoutParams(-1,-2));
            item.addView(copy,0,new LinearLayout.LayoutParams(0,-2,1));
            item.getLayoutParams().height=ViewGroup.LayoutParams.WRAP_CONTENT;
            item.setMinimumHeight(home.dp(50));
        }else{
            LinearLayout.LayoutParams position=new LinearLayout.LayoutParams(-2,-2);
            position.setMarginEnd(home.dp(8));
            item.addView(date,1,position);
        }
        final int job=home.pageGeneration();
        // ponytail: Refresh when Home is rendered; a missing date leaves the row usable.
        home.pageWorkers().execute(()->{
            try{
                ChurchGuideData.Entry latest=ChurchGuideData.bulletins(1).entries.get(0);
                String issueDate=ChurchGuideData.bulletinIssueDate(latest.title);
                if(issueDate.isEmpty())return;
                home.uiHandler().post(()->{
                    if(job!=home.pageGeneration())return;
                    date.setText(issueDate);
                    date.setVisibility(View.VISIBLE);
                    item.setContentDescription(label+", "+issueDate);
                });
            }catch(java.io.IOException unavailable){
                AppLog.w("LogosboxChurch","Could not read the latest bulletin date",unavailable);
            }
        });
    }
    void homeNewsCard(HomeTile tile,ChurchGuideData.Archive news){
        LinearLayout church=tile.body;
        LinearLayout preview=home.column();
        int count=AppSettings.prefs(home).getInt(HOME_NEWS_OPTION,3);
        int selected=1;
        String[] choices=new String[HOME_NEWS_COUNTS.length];
        for(int i=0;i<choices.length;i++){
            choices[i]=HOME_NEWS_COUNTS[i]==0?"숨김":HOME_NEWS_COUNTS[i]+"건";
            if(HOME_NEWS_COUNTS[i]==count)selected=i;
        }
        AppleStyle.Stepper stepper=new AppleStyle.Stepper(home,"홈 교우소식 개수",choices,selected,index->{
            int updated=HOME_NEWS_COUNTS[index];
            AppSettings.prefs(home).edit().putInt(HOME_NEWS_OPTION,updated).apply();
            showHomeNews(preview,news,updated);
        });
        LinearLayout countRow=home.row();
        countRow.setPadding(home.dp(14),0,home.dp(8),home.dp(4));
        countRow.addView(home.text("미리보기 개수",14,AppleStyle.SECONDARY,false),
            new LinearLayout.LayoutParams(0,-2,1));
        countRow.addView(stepper);
        tile.editor.addView(countRow,new LinearLayout.LayoutParams(-1,-2));
        homeNewsHeader(church,"교우소식",ChurchGuideActivity.NEWS);
        church.addView(preview,new LinearLayout.LayoutParams(-1,-2));
        showHomeNews(preview,news,HOME_NEWS_COUNTS[selected]);
    }

    void homeNewsHeader(LinearLayout church,String label,String screen){
        TextView more=home.text("더 보기",13,AppleStyle.SECONDARY,false);
        more.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        LinearLayout header=home.addMenuAction(church,label,LogosIcons.Icon.NEWS,()->home.openChurchGuide(screen));
        LinearLayout.LayoutParams spacing=new LinearLayout.LayoutParams(-2,-2);
        spacing.setMarginEnd(home.dp(4));
        header.addView(more,1,spacing);
        header.setContentDescription(label+" 더 보기");
    }
    void homeNewspaperCard(LinearLayout church){
        homeNewsHeader(church,"연세뉴스",ChurchGuideActivity.NEWSPAPER);
        AppleStyle.addDivider(church,16);
        LinearLayout list=home.column();
        church.addView(list,new LinearLayout.LayoutParams(-1,-2));
        loadHomeNewspaper(list);
    }

    void loadHomeNewspaper(LinearLayout list){
        final TextView status=home.loadingSkeleton(list,3,"최근 기사를 불러오는 중…");
        final int job=home.pageGeneration();
        home.pageWorkers().execute(()->{
            try{
                java.util.List<ChurchGuideData.Entry> articles=ChurchGuideData.recentNewspaper(3);
                TextView[] excerpts=new TextView[articles.size()];
                java.util.concurrent.CountDownLatch rowsReady=new java.util.concurrent.CountDownLatch(1);
                home.uiHandler().post(()->{
                    try{
                        if(home.isFinishing()||job!=home.pageGeneration())return;
                        if(articles.isEmpty()){
                            home.showSkeletonStatus(list,status,"아직 올라온 기사가 없어요.");
                            return;
                        }
                        list.removeAllViews();
                        list.setMinimumHeight(0);
                        for(int i=0;i<articles.size();i++){
                            ChurchGuideData.Entry entry=articles.get(i);
                            LinearLayout item=ChurchGuideActivity.addArticleRow(home,list,entry,()->{
                                home.prepareInternalNavigation();
                                ChurchGuideActivity.openNewspaper(home,entry);
                            });
                            excerpts[i]=addHomeExcerpt(item,3);
                        }
                    }finally{
                        rowsReady.countDown();
                    }
                });
                try{
                    if(!rowsReady.await(5,java.util.concurrent.TimeUnit.SECONDS))return;
                }catch(InterruptedException interrupted){
                    Thread.currentThread().interrupt();
                    return;
                }
                for(int i=0;i<articles.size()&&job==home.pageGeneration();i++){
                    if(excerpts[i]==null)continue;
                    final int index=i;
                    final ChurchGuideData.Entry article=articles.get(i);
                    ChurchGuideData.fetches().execute(()->{
                        if(job!=home.pageGeneration())return;
                        try{
                            String excerpt=ChurchGuideData.newspaperExcerpt(article);
                            home.uiHandler().post(()->{
                                if(job==home.pageGeneration()&&excerpts[index]!=null)
                                    showHomeExcerpt(excerpts[index],excerpt);
                            });
                        }catch(java.io.IOException ignored){}
                    });
                }
            }catch(java.io.IOException unavailable){
                AppLog.w("LogosboxHome","church page load failed",unavailable);
                home.uiHandler().post(()->{
                    if(home.isFinishing()||job!=home.pageGeneration())return;
                    home.showSkeletonStatus(list,status,"기사를 불러오지 못했어요. 눌러서 다시 시도");
                    status.setMinimumHeight(home.dp(48));
                    status.setFocusable(true);
                    status.setOnClickListener(v->loadHomeNewspaper(list));
                });
            }
        });
    }

    static final class HomeNewsSummary{
        final ChurchGuideData.NewsTopic topic;
        final String excerpt;
        HomeNewsSummary(ChurchGuideData.NewsTopic topic,String excerpt){
            this.topic=topic;
            this.excerpt=excerpt;
        }
    }

    private HomeNewsSummary homeNewsSummary(ChurchGuideData.Entry entry)throws java.io.IOException{
        HomeNewsSummary summary=homeNewsSummaries.get(entry.id);
        if(summary!=null)return summary;
        String body=ChurchGuideData.newsBody(entry.id);
        ChurchGuideData.NewsTopic topic=ChurchGuideData.newsTopic(entry.title,body);
        summary=new HomeNewsSummary(topic,ChurchGuideData.homeNewsExcerpt(entry.title,body,topic));
        homeNewsSummaries.put(entry.id,summary);
        return summary;
    }

    TextView addHomeNewsPreview(LinearLayout list,ChurchGuideData.Entry entry){
        LinearLayout item=ChurchGuideActivity.addNewsRow(home,list,entry,()->{
            home.prepareInternalNavigation();
            ChurchGuideActivity.openNews(home,entry);
        });
        return addHomeExcerpt(item,2);
    }
    TextView addHomeExcerpt(LinearLayout item,int maxLines){
        TextView excerpt=home.text("",13,AppleStyle.SECONDARY,false);
        excerpt.setMaxLines(maxLines);
        excerpt.setEllipsize(TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams spacing=new LinearLayout.LayoutParams(-1,-2);
        spacing.topMargin=home.dp(5);
        spacing.bottomMargin=home.dp(3);
        ChurchGuideActivity.insertBeforeDate(item,excerpt,spacing);
        excerpt.setVisibility(View.GONE);
        return excerpt;
    }

    void showHomeExcerpt(TextView view,String excerpt){
        if(excerpt.isEmpty())return;
        view.setText(excerpt);
        view.setVisibility(View.VISIBLE);
    }

    void loadHomeNewsTopics(ChurchGuideData.Archive archive,
        java.util.Map<ChurchGuideData.NewsTopic,LinearLayout> panels){
        final int job=home.pageGeneration();
        home.pageWorkers().execute(()->{
            java.util.Map<ChurchGuideData.NewsTopic,Integer> found=new java.util.EnumMap<>(ChurchGuideData.NewsTopic.class);
            boolean incomplete=false;
            int unfilled=panels.size();
            // ponytail: Load at most three recent source pages, with three previews per visible topic.
            // Keep each topic home.screenMode() without crawling the church's full archive.
            for(int pageIndex=0;pageIndex<3&&job==home.pageGeneration();pageIndex++){
                ChurchGuideData.EntryPage batch;
                try{
                    synchronized(archive){batch=archive.read(pageIndex,30);}
                }catch(java.io.IOException unavailable){
                    AppLog.w("LogosboxHome","church archive page failed",unavailable);
                    incomplete=true;
                    break;
                }
                java.util.List<ChurchGuideData.Entry> pageEntries=batch.entries;
                int pageSize=pageEntries.size();
                HomeNewsSummary[] ready=new HomeNewsSummary[pageSize];
                boolean[] failed=new boolean[pageSize];
                java.util.concurrent.CountDownLatch[] gates=new java.util.concurrent.CountDownLatch[pageSize];
                int started=0;
                for(int i=0;i<pageSize;i++){
                    if(job!=home.pageGeneration())return;
                    while(started<pageSize&&started<i+8){
                        final int index=started++;
                        gates[index]=new java.util.concurrent.CountDownLatch(1);
                        ChurchGuideData.fetches().execute(()->{
                            try{
                                if(job==home.pageGeneration())
                                    ready[index]=homeNewsSummary(pageEntries.get(index));
                            }catch(java.io.IOException unavailable){
                                failed[index]=true;
                            }finally{
                                gates[index].countDown();
                            }
                        });
                    }
                    try{
                        if(!gates[i].await(25,java.util.concurrent.TimeUnit.SECONDS)){
                            incomplete=true;
                            continue;
                        }
                    }catch(InterruptedException interrupted){
                        Thread.currentThread().interrupt();
                        return;
                    }
                    if(failed[i]||ready[i]==null){
                        incomplete=true;
                        continue;
                    }
                    HomeNewsSummary summary=ready[i];
                    ChurchGuideData.Entry entry=pageEntries.get(i);
                    LinearLayout panel=panels.get(summary.topic);
                    int count=found.containsKey(summary.topic)?found.get(summary.topic):0;
                    if(panel==null||count>=3)continue;
                    found.put(summary.topic,count+1);
                    home.uiHandler().post(()->{
                        if(home.isFinishing()||job!=home.pageGeneration())return;
                        if(count==0)panel.removeAllViews();
                        showHomeExcerpt(addHomeNewsPreview(panel,entry),summary.excerpt);
                    });
                    if(count==2&&--unfilled==0)break;
                }
                if(unfilled==0||!batch.hasMore)break;
            }
            String message=incomplete?"일부 소식을 불러오지 못했어요.":"최근 소식에 이 주제의 글이 없어요.";
            home.uiHandler().post(()->{
                if(home.isFinishing()||job!=home.pageGeneration())return;
                for(LinearLayout panel:panels.values()){
                    View first=panel.getChildAt(0);
                    if(first instanceof TextView)((TextView)first).setText(message);
                }
            });
        });
    }
    void showHomeNews(LinearLayout preview,ChurchGuideData.Archive archive,int count){
        final int request=++homeNewsRequest;
        preview.removeAllViews();
        if(count==0)return;
        final int job=home.pageGeneration();
        final TextView status=home.loadingSkeleton(preview,Math.min(3,Math.max(1,count)),"최근 교우소식을 불러오는 중…");
        home.pageWorkers().execute(()->{
            try{
                ChurchGuideData.EntryPage recent;
                synchronized(archive){
                    if(job!=home.pageGeneration()||request!=homeNewsRequest)return;
                    recent=archive.read(0,count);
                }
                TextView[] excerpts=new TextView[recent.entries.size()];
                java.util.concurrent.CountDownLatch rowsReady=new java.util.concurrent.CountDownLatch(1);
                home.uiHandler().post(()->{
                    try{
                        if(home.isFinishing()||job!=home.pageGeneration()||request!=homeNewsRequest||!preview.isAttachedToWindow())return;
                        if(recent.entries.isEmpty()){
                            home.showSkeletonStatus(preview,status,"아직 올라온 교우소식이 없어요.");
                            return;
                        }
                        preview.removeAllViews();
                        preview.setMinimumHeight(0);
                        AppleStyle.addDivider(preview,16);
                        LinearLayout list=home.column();
                        preview.addView(list,new LinearLayout.LayoutParams(-1,-2));
                        for(int i=0;i<recent.entries.size();i++)
                            excerpts[i]=addHomeNewsPreview(list,recent.entries.get(i));
                    }finally{
                        rowsReady.countDown();
                    }
                });
                try{
                    if(!rowsReady.await(5,java.util.concurrent.TimeUnit.SECONDS))return;
                }catch(InterruptedException interrupted){
                    Thread.currentThread().interrupt();
                    return;
                }
                for(int i=0;i<excerpts.length&&job==home.pageGeneration()&&request==homeNewsRequest;i++){
                    if(excerpts[i]==null)continue;
                    final int index=i;
                    final ChurchGuideData.Entry entry=recent.entries.get(i);
                    ChurchGuideData.fetches().execute(()->{
                        if(job!=home.pageGeneration()||request!=homeNewsRequest)return;
                        try{
                            String excerptText=homeNewsSummary(entry).excerpt;
                            if(excerptText.isEmpty())return;
                            home.uiHandler().post(()->{
                                TextView excerpt=excerpts[index];
                                if(job!=home.pageGeneration()||request!=homeNewsRequest||excerpt==null||!excerpt.isAttachedToWindow())return;
                                showHomeExcerpt(excerpt,excerptText);
                            });
                        }catch(java.io.IOException unavailable){
                            // The title and date still link to the published post.
                        }
                    });
                }
            }catch(java.io.IOException error){
                AppLog.w("LogosboxHome","member news failed",error);
                home.uiHandler().post(()->{
                    if(home.isFinishing()||job!=home.pageGeneration()||request!=homeNewsRequest||!preview.isAttachedToWindow())return;
                    home.showSkeletonStatus(preview,status,"최근 교우소식을 불러오지 못했어요.");
                });
            }
        });
    }
    Button quick(LinearLayout parent,String label,LogosIcons.Icon icon,boolean gapAfter,Runnable action){
        Button b=AppleStyle.button(home,label,false);
        b.setSingleLine(true);
        b.setEllipsize(TextUtils.TruncateAt.END);
        b.setTextSize(12.5f);
        b.setMinHeight(home.dp(42));
        b.setMinimumHeight(home.dp(42));
        b.setPadding(home.dp(4),0,home.dp(4),0);
        b.setBackground(AppleStyle.pressable(home,AppleStyle.subCardBackground(home,AppleStyle.SUB_CARD)));
        b.setTextColor(AppleStyle.INK);
        LogosIcons.start(b,icon);
        if(icon==LogosIcons.Icon.RECORD){
            android.graphics.drawable.Drawable d=b.getCompoundDrawablesRelative()[0];
            if(d!=null)d.mutate().setTint(AppleStyle.LIVE_DOT);
        }
        b.setOnClickListener(v->action.run());
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,home.dp(42),1);
        if(gapAfter)lp.setMarginEnd(home.dp(6));
        parent.addView(b,lp);
        return b;
    }
    void quickRecord(boolean audio){
        if(quickRecordChecking){
            Toast.makeText(home,"라이브 방송 상태를 확인하고 있어요",Toast.LENGTH_SHORT).show();return;
        }
        if(RecordingService.activeNow){
            Toast.makeText(home,"녹화·녹음 중이에요. 종료하려면 상단 알림창에서 중지·저장을 누르세요",Toast.LENGTH_LONG).show();return;
        }
        if(!AppSettings.enabled(home,audio?AppSettings.AUDIO_RECORD:AppSettings.VIDEO_RECORD)){
            Toast.makeText(home,"설정에서 "+(audio?"음성 녹음":"영상 녹화")+" 사용을 켜 주세요",Toast.LENGTH_LONG).show();return;
        }
        if(!AppSettings.wifiAllowed(home)){
            Toast.makeText(home,"Wi-Fi 전용 녹화 설정으로 녹화할 수 없어요",Toast.LENGTH_LONG).show();return;
        }
        quickRecordChecking=true;
        if(quickRecordStatus!=null){
            quickRecordStatus.setText((audio?"녹음":"녹화")+" 전 · 방송 상태 확인 중…");
            quickRecordStatus.setVisibility(View.VISIBLE);
            quickRecordStatus.setTextColor(AppleStyle.ACCENT);
        }
        home.pageWorkers().execute(()->{
            LiveBroadcastApi.LiveInfo live=null;
            String error=null;
            try{live=LiveBroadcastApi.current(home);}
            catch(Exception e){error=e.getMessage();AppLog.w("LogosboxHome","live info failed",e);}
            final LiveBroadcastApi.LiveInfo found=live;
            final String problem=error;
            home.uiHandler().post(()->{
                quickRecordChecking=false;
                if(home.isFinishing()||home.isDestroyed())return;
                if(found==null||!found.open||found.url==null){
                    String reason=problem!=null?"방송에 연결하지 못했어요. 인터넷 연결을 확인해 주세요.":
                        (found==null?"라이브 상태를 확인하지 못했어요":found.message);
                    if(quickRecordStatus!=null){
                        quickRecordStatus.setText((audio?"녹음":"녹화")+" 시작 안 됨 · "+reason);
                        quickRecordStatus.setTextColor(AppleStyle.ACCENT);
                    }
                    AppleStyle.dialogBuilder(home,audio?"지금은 라이브 녹음을 시작할 수 없어요":"지금은 라이브 녹화를 시작할 수 없어요")
                        .setMessage(reason+"\n\n홈의 라이브 화면에서 방송이 진행되는지 확인해 주세요.")
                        .setPositiveButton("라이브 화면",(d,w)->home.choose("live"))
                        .setNegativeButton("닫기",null).show();
                    return;
                }
                if(RecordingService.activeNow){
                    Toast.makeText(home,"이미 녹화 중이에요",Toast.LENGTH_SHORT).show();return;
                }
                Intent record=new Intent(home,RecordingService.class);
                record.setAction(RecordingService.ACTION_START);
                record.putExtra(RecordingService.EXTRA_URL,found.url);
                record.putExtra(RecordingService.EXTRA_MODE,
                    audio?RecordingService.MODE_AUDIO:"video");
                if(ForegroundServiceStarts.launch(home,record)){
                    if(quickRecordStatus!=null)
                        quickRecordStatus.setText("녹화 연결 요청 완료 · 실제 시작 여부는 상단 알림창에서 확인하세요");
                    Toast.makeText(home,audio?"라이브 녹음 연결 중":"라이브 녹화 연결 중",Toast.LENGTH_SHORT).show();
                }else{
                    AppLog.e("LogosboxHome","Recording start denied");
                    if(quickRecordStatus!=null)quickRecordStatus.setText(
                        audio?"녹음을 시작하지 못했어요. 다시 시도해 주세요.":"녹화를 시작하지 못했어요. 다시 시도해 주세요.");
                    Toast.makeText(home,"시작하지 못했어요. 다시 시도해 주세요.",Toast.LENGTH_LONG).show();
                }
            });
        });
    }

    void loadHome(){
        quickRecordStatus=null;
        quickRecordStop=null;
        quickRecordDiscard=null;
        quickRecordFinish=null;
        homeTiles.clear();
        home.homeNeedsReconnect=!home.hasNetwork();
        home.homePage().setFocusableInTouchMode(true);
        home.homePage().requestFocus();
        if(homeSearchHistory!=null)homeSearchHistory.removeAllViews();
        ChurchGuideData.Archive archive=new ChurchGuideData.Archive(ChurchGuideData::news);
        java.util.Map<ChurchGuideData.NewsTopic,LinearLayout> topics=new java.util.EnumMap<>(ChurchGuideData.NewsTopic.class);
        for(HomeLayout.Card card:homeCards)buildHomeTile(card,archive,topics);
        arrangeHomeCards(null);
        if(!topics.isEmpty())loadHomeNewsTopics(archive,topics);
    }

    private HomeTile buildHomeTile(HomeLayout.Card card,ChurchGuideData.Archive archive,
        java.util.Map<ChurchGuideData.NewsTopic,LinearLayout> topics){
        HomeTile tile=new HomeTile(card);
        homeTiles.put(card,tile);
        switch(card){
            case LIVE: renderHomeLiveCard(tile.body); break;
            case VIDEOS: loadHomeVideoFeed(tile.body); break;
            case BULLETIN: homeBulletinCard(tile.body,card.title); break;
            case WORSHIP:
                home.addMenuAction(tile.body,card.title,LogosIcons.Icon.CALENDAR,()->home.openChurchGuide(ChurchGuideActivity.WORSHIP));
                break;
            case NEWSPAPER: homeNewspaperCard(tile.body); break;
            case NEWS: homeNewsCard(tile,archive); break;
            default:
                tile.body.addView(AppleStyle.sectionLabel(home,card.title),home.verticalSpace(0,0));
                LinearLayout panel=home.menuGroup(tile.body);
                TextView status=AppleStyle.centerLabel(home,"최근 소식을 확인하는 중…",13,AppleStyle.SECONDARY,false);
                status.setPadding(home.dp(15),home.dp(11),home.dp(15),home.dp(11));
                panel.addView(status,new LinearLayout.LayoutParams(-1,-2));
                topics.put(card.topic,panel);
                break;
        }
        return tile;
    }

    void arrangeHomeCards(View anchor){
        int oldTop=anchor==null?0:screenY(anchor);
        ScrollView positionedScroll=home.activeScroll();
        LinearLayout positionedPage=home.homePage();
        // ponytail: Reuse mounted previews so reordering never waits for a feed to reload.
        for(HomeTile tile:homeTiles.values()){
            if(tile.getParent() instanceof ViewGroup)((ViewGroup)tile.getParent()).removeView(tile);
        }
        home.homePage().removeAllViews();
        if(!homeEditing){
            if(homeSearchBar==null)homeSearchBar=createHomeSearchBar();
            if(homeSearchBar.getParent() instanceof ViewGroup)
                ((ViewGroup)homeSearchBar.getParent()).removeView(homeSearchBar);
            home.homePage().addView(homeSearchBar,home.verticalSpace(0,12));
        }else if(homeSearchHistory!=null)homeSearchHistory.removeAllViews();
        if(homeCards.isEmpty()){
            home.pageHeading("홈 카드가 없어요",homeEditing?"상단의 카드 추가에서 원하는 카드를 골라 주세요.":
                "화면을 3초 동안 꾹 눌러 카드를 추가할 수 있어요.");
            return;
        }
        LinearLayout compactGuide=null;
        boolean shownGuideHeading=false;
        for(int index=0;index<homeCards.size();index++){
            HomeLayout.Card card=homeCards.get(index);
            HomeTile tile=homeTiles.get(card);
            tile.showControls(index);
            if(!homeEditing&&card.isChurchGuide()){
                if(!shownGuideHeading){
                    if(index+1<homeCards.size()&&homeCards.get(index+1).isChurchGuide())
                        home.homePage().addView(AppleStyle.sectionLabel(home,"교회 안내"),home.verticalSpace(0,0));
                    shownGuideHeading=true;
                }
                if(card==HomeLayout.Card.BULLETIN||card==HomeLayout.Card.WORSHIP){
                    if(compactGuide==null)compactGuide=home.menuGroup();
                    else AppleStyle.addDivider(compactGuide,64);
                    compactGuide.addView(tile,new LinearLayout.LayoutParams(-1,-2));
                }else{
                    compactGuide=null;
                    LinearLayout single=home.menuGroup();
                    single.addView(tile,new LinearLayout.LayoutParams(-1,-2));
                }
            }else{
                compactGuide=null;
                shownGuideHeading=false;
                home.homePage().addView(tile,home.verticalSpace(0,homeEditing?8:0));
            }
        }
        if(anchor!=null)positionedPage.getViewTreeObserver().addOnPreDrawListener(new android.view.ViewTreeObserver.OnPreDrawListener(){
            @Override public boolean onPreDraw(){
                positionedPage.getViewTreeObserver().removeOnPreDrawListener(this);
                if(home.activeScroll()==positionedScroll&&anchor.isAttachedToWindow()){
                    home.activeScroll().scrollBy(0,screenY(anchor)-oldTop);
                    if(draggedTile!=null)positionHomeDrag();
                }
                return true;
            }
        });
    }

    void loadHomeVideoFeed(LinearLayout parent){
        parent.addView(AppleStyle.sectionLabel(home,"최근 예배 · 찬양"),home.verticalSpace(0,0));
        TextView sub=home.text("최근 영상부터 편하게 이어서 볼 수 있어요",12,AppleStyle.SECONDARY,false);
        sub.setPadding(home.dp(4),0,home.dp(4),home.dp(4));
        parent.addView(sub,home.verticalSpace(0,2));
        final LinearLayout feed=home.column();
        feed.addView(AppleStyle.spinner(home,"최근 영상을 불러오는 중"));
        parent.addView(feed,home.verticalSpace(0,4));
        final int job=home.pageGeneration();
        home.pageWorkers().execute(()->{
            try{
                final JSONArray sections=new JSONArray(
                    home.request("tv_home.php?mt="+home.encoded(home.accountId())+"&pg=1&list_qty=50"));
                home.uiHandler().post(()->{
                    if(home.isFinishing()||job!=home.pageGeneration()||!"home".equals(home.screenMode()))return;
                    feed.removeAllViews();
                    home.useContentTarget(feed);
                    try{
                        boolean foundWorship=false;
                        if(sections.length()==0){
                            TextView empty=AppleStyle.centerLabel(home,"아직 표시할 최신 영상이 없어요.",14,AppleStyle.SECONDARY,false);
                            empty.setPadding(home.dp(16),home.dp(20),home.dp(16),home.dp(20));
                            feed.addView(empty,new LinearLayout.LayoutParams(-1,-2));
                        }
                        for(int i=0;i<sections.length();i++){
                            JSONObject section=sections.optJSONObject(i);
                            if(section==null)continue;
                            String key=section.optString("key","");
                            String title=section.optString("category","최근 영상");
                            JSONArray banners=section.optJSONArray("bannerimg");
                            if(i==0&&banners!=null&&banners.length()>0){
                                JSONObject banner=banners.optJSONObject(0);
                                if(banner!=null)showBanner(banner);
                            }
                            JSONArray groups=section.optJSONArray("items");
                            if(groups==null)continue;
                            JSONArray videos=flatten(groups);
                            if(videos.length()==0)continue;
                            if("B139".equals(key)||title.contains("예배"))foundWorship=true;
                            sectionHeader(title,()->{
                                String go=key.isEmpty()?keyForTitle(title):key;
                                if("B139".equals(go))home.choose("sermons");
                                else if("R000".equals(go))home.choose("replay");
                                else home.categories.show(title,go,true);
                            });
                            for(int n=0;n<Math.min(5,videos.length());n++){
                                JSONObject item=videos.optJSONObject(n);
                                if(item!=null)home.addVideo(item,
                                    key.isEmpty()?keyForTitle(title):key,videos,n);
                            }
                        }
                        if(!foundWorship)addOfflineWorshipEntry();
                    }catch(Exception renderError){
                        AppLog.e("LogosboxMotion","Home feed render failed",renderError);
                        TextView note=AppleStyle.centerLabel(home,"영상 목록을 표시하지 못했어요.",13,AppleStyle.SECONDARY,false);
                        note.setPadding(home.dp(16),home.dp(14),home.dp(16),home.dp(14));
                        feed.addView(note,new LinearLayout.LayoutParams(-1,-2));
                    }finally{
                        home.useContentTarget(null);
                    }
                    // The persisted live card doesn't blink while video cards
                    // arrive: only the new feed gently eases into its space.
                    feed.setAlpha(0f);
                    feed.setTranslationY(home.dp(11));
                    feed.animate().alpha(1f).translationY(0)
                        .setDuration(265)
                        .setInterpolator(new android.view.animation.DecelerateInterpolator())
                        .start();
                });
            }catch(Exception error){
                AppLog.w("LogosboxHome","home feed load failed",error);
                home.uiHandler().post(()->{
                    if(home.isFinishing()||job!=home.pageGeneration()||!"home".equals(home.screenMode()))return;
                    feed.removeAllViews();
                    TextView note=AppleStyle.centerLabel(home,"영상 목록을 불러오지 못했어요. 연결을 확인해 주세요.",
                        13,AppleStyle.SECONDARY,false);
                    note.setPadding(home.dp(16),home.dp(14),home.dp(16),home.dp(6));
                    feed.addView(note,new LinearLayout.LayoutParams(-1,-2));
                    Button retry=home.button("영상 목록 다시 불러오기");
                    retry.setOnClickListener(v->home.refreshHomeContent());
                    feed.addView(retry,home.verticalSpace(3,14));
                    home.useContentTarget(feed);
                    try{addOfflineWorshipEntry();}finally{home.useContentTarget(null);}
                });
            }
        });
    }

    void addOfflineWorshipEntry(){
        sectionHeader("예배",()->home.choose("sermons"));
        TextView note=AppleStyle.centerLabel(home,"저장된 목록에서도 예배를 찾을 수 있어요.",13,AppleStyle.SECONDARY,false);
        note.setPadding(home.dp(16),home.dp(4),home.dp(16),home.dp(8));
        home.resultsParent().addView(note,new LinearLayout.LayoutParams(-1,-2));
    }

    String keyForTitle(String category){
        if(category.contains("찬양"))return "B140";
        if(category.contains("다시"))return "R000";
        return "B139";
    }
    JSONArray flatten(JSONArray groups){
        JSONArray result=new JSONArray();
        for(int i=0;i<groups.length();i++){
            JSONObject group=groups.optJSONObject(i);
            if(group==null)continue;
            JSONArray arr=group.optJSONArray("videos");
            if(arr==null)continue;
            for(int j=0;j<arr.length();j++){
                JSONObject video=arr.optJSONObject(j);
                if(video!=null)result.put(video);
            }
        }
        return result;
    }
    void showBanner(JSONObject banner){
        String image=banner.optString("thumbnail","");
        String url=banner.optString("url","");
        if(image.isEmpty()||url.isEmpty())return;
        LinearLayout panel=home.column();
        panel.setBackground(AppleStyle.cardBackground(home));
        AppleStyle.styleCardElevation(panel);
        panel.setClipToOutline(true);
        panel.setPadding(home.dp(10),home.dp(10),home.dp(10),home.dp(12));
        ImageView cover=new ImageView(home);
        cover.setScaleType(ImageView.ScaleType.CENTER_CROP);
        cover.setBackground(home.bg(AppleStyle.CONTROL,12));
        cover.setClipToOutline(true);
        panel.addView(cover,new LinearLayout.LayoutParams(-1,home.dp(170)));
        home.loadImage(cover,image,650);
        TextView desc=home.text("추천 영상 바로보기",14,AppleStyle.INK,true);
        LogosIcons.start(desc,LogosIcons.Icon.PLAY);
        desc.setPadding(home.dp(5),home.dp(10),0,0);
        panel.addView(desc);
        home.resultsParent().addView(panel,home.verticalSpace(4,14));
        panel.setOnClickListener(v->home.openStream(url));
    }
    void sectionHeader(String title,Runnable more){
        LinearLayout bar=home.row();
        TextView t=home.text(title,18,AppleStyle.INK,true);
        bar.addView(t,new LinearLayout.LayoutParams(0,-2,1));
        if(more!=null){
            Button b=home.button("더보기");
            AppleStyle.quietAction(b,false);
            b.setTextColor(AppleStyle.ACCENT);
            b.setPadding(home.dp(10),0,home.dp(2),0);
            LogosIcons.end(b,LogosIcons.Icon.CHEVRON);
            b.setOnClickListener(v->more.run());
            b.setMinHeight(home.dp(40));
            b.setMinimumHeight(home.dp(40));
            bar.addView(b,new LinearLayout.LayoutParams(-2,-2));
        }
        home.resultsParent().addView(bar,home.verticalSpace(13,7));
    }
}
