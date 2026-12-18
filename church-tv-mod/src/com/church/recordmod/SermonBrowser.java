package com.church.recordmod;

import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Future;

/** Sermon list: search, year, topic filters, and catalog pages. */
final class SermonBrowser {
    private static final Map<String,SermonCatalogSync> CATALOG_SESSIONS=new HashMap<>();
    private final MobileHomeActivity home;
    private final ExecutorService publisherWorker=java.util.concurrent.Executors.newFixedThreadPool(2);
    private int sermonYear=0,sermonVisibleLimit=20;
    private String sermonQuery="",sermonCategory="",sermonTopic="";
    private String publisherTopic="",publisherState="";
    private java.util.Set<String> publisherTitles=java.util.Collections.emptySet();
    private java.util.Map<String,Integer> sermonTopicKinds=java.util.Collections.emptyMap();
    private long publisherVersion=0;
    private long publisherRequest=0;
    private Future<?> publisherTask;
    private TextView publisherHint;
    private Button publisherRetry;
    private boolean sermonLoading;
    private java.util.List<MergedSermons.Entry> sermonResults=java.util.Collections.emptyList();
    private java.util.List<Integer> sermonYears=java.util.Collections.emptyList();
    private SermonCatalog.Snapshot sermonPendingSnapshot;
    private long sermonShownRevision=-1;
    private volatile SermonCatalogSync sermonCatalogSync;
    private boolean catalogInitFailed;
    private LinearLayout sermonItems;
    private TextView sermonStatus,sermonTailStatus;
    private android.widget.ProgressBar sermonProgress,sermonTailSpinner;
    private Button sermonMore,sermonRefresh,sermonRetry,sermonTailRetry;
    private long lastSermonExpand;
    private boolean sermonExpandPosted;
    SermonBrowser(MobileHomeActivity home){this.home=home;}
    LinearLayout list(){return sermonItems;}
    void save(Bundle out){
        out.putInt("sermon_year",sermonYear);
        out.putString("sermon_query",sermonQuery);
        out.putString("sermon_category",sermonCategory);
        out.putString("sermon_topic",sermonTopic);
    }
    void restore(Bundle state){
        sermonYear=state.getInt("sermon_year",0);
        sermonQuery=state.getString("sermon_query","");
        sermonCategory=state.getString("sermon_category","");
        sermonTopic=state.getString("sermon_topic","");
    }
    void close(){
        if(publisherTask!=null)publisherTask.cancel(true);
        publisherWorker.shutdownNow();
    }
    String topicLabel(String identity){
        if(!"sermons".equals(home.screenMode())||sermonTopic.isEmpty())return null;
        Integer kind=sermonTopicKinds.get(identity);
        if(kind==null)return null;
        return kind==SermonPublisher.PUBLISHER_TITLE?"말씀사 제목 일치":"제목 관련";
    }
    void tick(){
        SermonCatalogSync sync=sermonCatalogSync;
        String current=home.screenMode();
        if(sync==null)return;
        if("sermons".equals(current)||"worship".equals(current)||"home".equals(current))sync.startIfDue();
        if("sermons".equals(current)){
            updateStatus();
            if(!sermonLoading&&sync.catalog().revision()!=sermonShownRevision)refresh(false);
        }
    }
    void loadCatalog(String account){
        catalogInitFailed=false;
        final File catalogFiles=home.getFilesDir(),catalogCache=home.getCacheDir();
        home.pageWorkers().execute(()->{
            try{
                SermonCatalogSync sync=obtainCatalog(catalogFiles,catalogCache,account);
                sync.startIfDue();
                home.uiHandler().post(()->{
                    if(home.isFinishing()||(android.os.Build.VERSION.SDK_INT>=17&&home.isDestroyed()))return;
                    sermonCatalogSync=sync;
                    if("sermons".equals(home.screenMode()))refresh(false);
                });
            }catch(Exception error){home.uiHandler().post(()->{catalogInitFailed=true;if("sermons".equals(home.screenMode()))updateStatus();});}
        });
    }
    void show(){
        home.clearVideoCards();
        sermonLoading=false;sermonVisibleLimit=20;sermonShownRevision=-1;lastSermonExpand=0;sermonExpandPosted=false;
        sermonResults=java.util.Collections.emptyList();sermonYears=java.util.Collections.emptyList();
        sermonPendingSnapshot=null;
        LinearLayout page=home.homePage();
        page.removeAllViews();
        home.setSubHeader("예배 다시보기");
        LinearLayout searchRow=row();
        EditText search=new EditText(home);
        search.setSingleLine(true);search.setTextSize(15);search.setTextColor(AppleStyle.INK);
        search.setHintTextColor(AppleStyle.TERTIARY);search.setHint("말씀 제목 검색");
        search.setTypeface(AppleStyle.font(home,false));
        search.setText(sermonQuery);search.setPadding(dp(14),0,dp(14),0);
        search.setBackground(AppleStyle.bordered(home,AppleStyle.SURFACE,AppleStyle.INPUT));search.setImeOptions(3);
        LogosIcons.start(search,LogosIcons.Icon.SEARCH);
        android.graphics.drawable.Drawable searchIcon=search.getCompoundDrawablesRelative()[0];
        if(searchIcon!=null)searchIcon.mutate().setTint(AppleStyle.TERTIARY);
        searchRow.addView(search,new LinearLayout.LayoutParams(0,dp(46),1));
        Button submit=button("검색");
        submit.setBackground(AppleStyle.pressable(home,AppleStyle.softAccentBackground(home,AppleStyle.INPUT)));
        submit.setTextColor(AppleStyle.ACCENT);
        submit.setMinHeight(dp(46));submit.setMinimumHeight(dp(46));
        submit.setPadding(dp(16),0,dp(16),0);
        LinearLayout.LayoutParams submitSize=new LinearLayout.LayoutParams(-2,dp(46));
        submitSize.leftMargin=dp(8);searchRow.addView(submit,submitSize);
        Runnable doSearch=()->{
            String value=search.getText().toString().trim();
            InputMethodManager imm=(InputMethodManager)home.getSystemService(MobileHomeActivity.INPUT_METHOD_SERVICE);
            if(imm!=null)imm.hideSoftInputFromWindow(search.getWindowToken(),0);
            if(!value.equals(sermonQuery)){sermonQuery=value;home.bumpGeneration();show();}
        };
        submit.setOnClickListener(v->doSearch.run());
        search.setOnEditorActionListener((v,action,event)->{doSearch.run();return true;});
        page.addView(searchRow,verticalSpace(4,10));
        LinearLayout filters=row();
        String year=sermonYear==0?"전체 연도":sermonYear+"년";
        Button yearButton=AppleStyle.button(home,year,false);
        LogosIcons.end(yearButton,LogosIcons.Icon.DOWN);
        yearButton.setBackground(AppleStyle.pressable(home,AppleStyle.rounded(home,AppleStyle.SURFACE,AppleStyle.BUTTON)));
        yearButton.setTextSize(14);
        yearButton.setMinHeight(dp(44));yearButton.setMinimumHeight(dp(44));
        yearButton.setPadding(dp(12),0,dp(12),0);
        yearButton.setContentDescription("예배 연도 선택, 현재 "+year);
        yearButton.setOnClickListener(v->pickYear());
        int applied=(sermonTopic.isEmpty()?0:1)+(sermonCategory.isEmpty()?0:1);
        Button filterButton=AppleStyle.button(home,applied==0?"필터":"필터 · "+applied,false);
        LogosIcons.end(filterButton,LogosIcons.Icon.DOWN);
        filterButton.setBackground(AppleStyle.pressable(home,AppleStyle.rounded(home,AppleStyle.SURFACE,AppleStyle.BUTTON)));
        filterButton.setTextSize(14);
        filterButton.setMinHeight(dp(44));filterButton.setMinimumHeight(dp(44));
        filterButton.setPadding(dp(12),0,dp(12),0);
        filterButton.setContentDescription("말씀 주제와 예배 종류 필터");
        filterButton.setOnClickListener(v->pickFilters());
        LinearLayout.LayoutParams yearSize=new LinearLayout.LayoutParams(0,dp(44),1);
        yearSize.setMarginEnd(dp(8));
        filters.addView(yearButton,yearSize);
        filters.addView(filterButton,new LinearLayout.LayoutParams(0,dp(44),1));
        page.addView(filters,verticalSpace(0,10));
        if(applied>0){
            String selected=sermonTopic+(applied==2?" · ":"")+sermonCategory;
            page.addView(text(selected,13,AppleStyle.SECONDARY,false),verticalSpace(0,7));
        }
        publisherHint=null;publisherRetry=null;
        if(!sermonTopic.isEmpty()){
            publisherHint=text("말씀사 주제를 확인하고 있어요…",12,AppleStyle.SECONDARY,false);
            publisherHint.setPadding(dp(3),dp(2),dp(3),dp(6));page.addView(publisherHint);
            publisherRetry=button("말씀사 주제 다시 확인");publisherRetry.setVisibility(View.GONE);
            publisherRetry.setOnClickListener(v->startPublisherLookup(true));page.addView(publisherRetry,verticalSpace(0,6));
            startPublisherLookup(false);updatePublisherHint();
        }else if(!publisherTopic.isEmpty()){
            if(publisherTask!=null)publisherTask.cancel(true);publisherTopic="";publisherTitles=java.util.Collections.emptySet();publisherVersion++;
        }
        // Status as animation, not text (5.26.116): thin indeterminate bar while loading/syncing.
        sermonProgress=new android.widget.ProgressBar(home,null,android.R.attr.progressBarStyleHorizontal);
        sermonProgress.setIndeterminate(true);
        if(android.os.Build.VERSION.SDK_INT>=21)sermonProgress.setIndeterminateTintList(android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT));
        sermonProgress.setContentDescription("예배 목록을 확인하고 있어요");
        LinearLayout.LayoutParams bar=new LinearLayout.LayoutParams(-1,dp(2));bar.bottomMargin=dp(8);
        page.addView(sermonProgress,bar);
        sermonStatus=text("",13,AppleStyle.SECONDARY,false);
        sermonStatus.setGravity(Gravity.CENTER);
        sermonStatus.setPadding(dp(16),dp(2),dp(16),dp(9));
        sermonStatus.setVisibility(View.GONE);
        page.addView(sermonStatus,new LinearLayout.LayoutParams(-1,-2));
        sermonRetry=button("목록 다시 확인");
        sermonRetry.setVisibility(View.GONE);
        sermonRetry.setOnClickListener(v->{
            SermonCatalogSync sync=sermonCatalogSync;
            if(sync==null)loadCatalog(home.accountId());else sync.retry();
            updateStatus();
        });
        page.addView(sermonRetry,verticalSpace(0,8));
        sermonRefresh=button("새 말씀 확인 · 최신순 보기");sermonRefresh.setVisibility(View.GONE);
        sermonRefresh.setOnClickListener(v->{if(sermonPendingSnapshot!=null){sermonVisibleLimit=20;applySnapshot(sermonPendingSnapshot,true);}});
        page.addView(sermonRefresh,verticalSpace(0,8));
        sermonItems=column();page.addView(sermonItems,verticalSpace(0,4));
        sermonTailStatus=text("",13,AppleStyle.SECONDARY,false);
        sermonTailStatus.setPadding(dp(16),dp(8),dp(16),dp(8));
        sermonTailStatus.setGravity(Gravity.CENTER);sermonTailStatus.setVisibility(View.GONE);
        page.addView(sermonTailStatus,verticalSpace(0,4));
        sermonTailSpinner=new android.widget.ProgressBar(home);
        sermonTailSpinner.setIndeterminate(true);
        if(android.os.Build.VERSION.SDK_INT>=21)sermonTailSpinner.setIndeterminateTintList(android.content.res.ColorStateList.valueOf(AppleStyle.ACCENT));
        sermonTailSpinner.setContentDescription("말씀 목록을 더 확인하고 있어요");
        sermonTailSpinner.setVisibility(View.GONE);
        LinearLayout.LayoutParams spin=new LinearLayout.LayoutParams(dp(24),dp(24));
        spin.gravity=Gravity.CENTER_HORIZONTAL;spin.topMargin=dp(8);spin.bottomMargin=dp(8);
        page.addView(sermonTailSpinner,spin);
        sermonTailRetry=button("목록 다시 확인");sermonTailRetry.setVisibility(View.GONE);
        sermonTailRetry.setOnClickListener(v->{
            SermonCatalogSync sync=sermonCatalogSync;
            if(sync==null)loadCatalog(home.accountId());else sync.retry();
            updateStatus();
        });
        page.addView(sermonTailRetry,verticalSpace(0,8));
        sermonMore=button("말씀 더 보기");sermonMore.setVisibility(View.GONE);
        sermonMore.setOnClickListener(v->showMore());
        page.addView(sermonMore,verticalSpace(5,8));
        updateStatus();refresh(true);
    }
    void maybeExpand(ScrollView target){
        if(target!=home.activeScroll()||!"sermons".equals(home.screenMode())||sermonItems==null||sermonResults==null)return;
        if(sermonItems.getChildCount()>=sermonResults.size())return;
        View content=target.getChildAt(0);if(content==null||target.getHeight()<=0||content.getHeight()<=0)return;
        if(target.getScrollY()+target.getHeight()<content.getBottom()-dp(220))return;
        long now=android.os.SystemClock.uptimeMillis(),delay=400-(now-lastSermonExpand);
        if(delay>0){
            if(!sermonExpandPosted){
                sermonExpandPosted=true;
                target.postDelayed(()->{sermonExpandPosted=false;maybeExpand(target);},delay);
            }
            return;
        }
        lastSermonExpand=now;showMore();
    }
    private void startPublisherLookup(boolean retry){
        if(sermonTopic.isEmpty()||(!retry&&sermonTopic.equals(publisherTopic)))return;
        if(publisherTask!=null)publisherTask.cancel(true);
        final String topic=sermonTopic;final long request=++publisherRequest;
        publisherTopic=topic;publisherState="loading";
        publisherTitles=java.util.Collections.emptySet();publisherVersion++;
        updatePublisherHint();
        Handler handler=home.uiHandler();
        publisherTask=publisherWorker.submit(()->{
            PublisherCatalog catalog=new PublisherCatalog(new File(home.getFilesDir(),"publisher_topics"));
            catalog.update(topic,PublisherCatalog::request,(titles,state)->handler.post(()->{
                if(request!=publisherRequest||home.isFinishing()||!topic.equals(sermonTopic))return;
                publisherTitles=titles;publisherState=state;publisherVersion++;updatePublisherHint();
                if("sermons".equals(home.screenMode())&&!sermonLoading)refresh(false);
            }));
        });
    }
    private void updatePublisherHint(){
        if(publisherHint==null)return;
        String prefix="제목이 같은 영상과 주제에 맞는 영상을 보여드려요.";
        if("partial".equals(publisherState))prefix+="\n일부 영상만 확인했어요.";
        else if("failed".equals(publisherState))prefix+=publisherTitles.isEmpty()?
            "\n말씀사 분류를 확인하지 못해 제목 관련 결과를 보여드려요.":"\n연결하지 못해 확인된 분류를 사용하고 있어요.";
        publisherHint.setText(prefix);
        if(sermonProgress!=null)updateStatus();
        if(publisherRetry!=null)publisherRetry.setVisibility("failed".equals(publisherState)?View.VISIBLE:View.GONE);
    }
    private void pickTopic(){
        java.util.List<String> topics=SermonTopics.labels();
        String[] labels=new String[topics.size()+1];labels[0]="전체 주제";
        int selected=0;
        for(int i=0;i<topics.size();i++){
            labels[i+1]=topics.get(i);
            if(labels[i+1].equals(sermonTopic))selected=i+1;
        }
        AppleStyle.dialogBuilder(home,"말씀 주제 선택")
            .setSingleChoiceItems(labels,selected,(dialog,which)->{
                String chosen=which==0?"":labels[which];dialog.dismiss();
                if(!chosen.equals(sermonTopic)){sermonTopic=chosen;home.bumpGeneration();show();}
            })
            .setNeutralButton("연세말씀사에서 보기",(dialog,which)->openPublisher())
            .setNegativeButton("뒤로",(dialog,which)->pickFilters())
            .setOnCancelListener(dialog->pickFilters()).show();
    }
    private void pickFilters(){
        String[] labels={
            "말씀 주제 · "+(sermonTopic.isEmpty()?"전체":sermonTopic),
            "예배 종류 · "+(sermonCategory.isEmpty()?"전체":sermonCategory)
        };
        android.app.AlertDialog.Builder dialog=AppleStyle.dialogBuilder(home,"예배 필터")
            .setItems(labels,(d,index)->{
                if(index==0)pickTopic();else pickCategory();
            }).setNegativeButton("닫기",null);
        if(!sermonQuery.isEmpty()||!sermonTopic.isEmpty()||!sermonCategory.isEmpty()||sermonYear!=0)
            dialog.setNeutralButton("조건 초기화",(d,index)->{
                sermonQuery="";sermonTopic="";sermonCategory="";sermonYear=0;home.bumpGeneration();show();
            });
        dialog.show();
    }
    private void openPublisher(){
        try{home.startActivity(new Intent(Intent.ACTION_VIEW,android.net.Uri.parse(SermonTopics.publisherUrl(sermonTopic))));}
        catch(Exception ignored){Toast.makeText(home,"연세말씀사 페이지를 열 수 없어요.",Toast.LENGTH_SHORT).show();}
    }
    private void pickCategory(){
        java.util.List<YbsCatalog.Section> sections=YbsCatalog.group("B139").sections;
        String[] labels=new String[sections.size()+1];labels[0]="전체 예배";
        int selected=0;
        for(int i=0;i<sections.size();i++){
            labels[i+1]=sections.get(i).title;
            if(labels[i+1].equals(sermonCategory))selected=i+1;
        }
        AppleStyle.dialogBuilder(home,"예배 종류 선택")
            .setSingleChoiceItems(labels,selected,(dialog,which)->{
                String chosen=which==0?"":labels[which];dialog.dismiss();
                if(!chosen.equals(sermonCategory)){sermonCategory=chosen;home.bumpGeneration();show();}
            }).setNegativeButton("뒤로",(dialog,which)->pickFilters())
            .setOnCancelListener(dialog->pickFilters()).show();
    }
    private void pickYear(){
        if(sermonYears.isEmpty()){Toast.makeText(home,"확인된 연도가 아직 없어요. 목록을 확인하고 있어요.",Toast.LENGTH_SHORT).show();return;}
        final java.util.List<Integer> available=new java.util.ArrayList<>(sermonYears);
        String[] labels=new String[available.size()+1];labels[0]="전체 연도";
        for(int i=0;i<available.size();i++)labels[i+1]=available.get(i)+"년";
        int current=sermonYear==0?0:available.indexOf(sermonYear)+1;
        if(current<0||current>=labels.length)current=0;
        AppleStyle.dialogBuilder(home,"예배가 있는 연도")
            .setSingleChoiceItems(labels,current,(dialog,which)->{
                int chosen=which==0?0:available.get(which-1);
                dialog.dismiss();
                if(chosen!=sermonYear){sermonYear=chosen;home.bumpGeneration();show();}
            }).setNegativeButton("닫기",null).show();
    }
    private void refresh(boolean force){
        SermonCatalogSync sync=sermonCatalogSync;
        if(sync==null||sermonLoading||!"sermons".equals(home.screenMode())){updateStatus();return;}
        sermonLoading=true;
        final int job=home.pageGeneration(),year=sermonYear;
        final String query=sermonQuery,category=sermonCategory,topic=sermonTopic;
        final java.util.Set<String> titles=new java.util.HashSet<>(publisherTitles);
        final long topicVersion=publisherVersion;
        final java.util.List<MergedSermons.Entry> previous=sermonResults;
        final int previousVisible=sermonItems==null?0:sermonItems.getChildCount();
        final boolean keepPosition=!force&&previousVisible>0&&home.activeScroll().getScrollY()>dp(250);
        home.pageWorkers().execute(()->{
            SermonCatalog.Snapshot result=null;
            try{result=sync.catalog().snapshot(query,category,year,topic,titles);}
            catch(Exception error){AppLog.w("LogosboxSermons","Cannot read catalog",error);}
            final SermonCatalog.Snapshot snapshot=result;
            final java.util.List<MergedSermons.Entry> stable=keepPosition&&snapshot!=null?
                SermonResults.keepVisiblePrefix(previous,previousVisible,snapshot.entries):null;
            home.uiHandler().post(()->{
                if(job!=home.pageGeneration()||home.isFinishing()||!"sermons".equals(home.screenMode()))return;
                sermonLoading=false;
                if(snapshot==null){catalogInitFailed=true;updateStatus();return;}
                if(topicVersion!=publisherVersion){refresh(force);return;}
                sermonYears=new java.util.ArrayList<>(snapshot.years);
                if(!force&&home.activeScroll().getScrollY()>dp(250)&&sermonItems.getChildCount()>0&&visibleChanged(snapshot)){
                    int visible=sermonItems.getChildCount();
                    sermonTopicKinds=snapshot.topicKinds;
                    sermonResults=stable!=null&&sermonResults==previous&&visible==previousVisible?stable:
                        SermonResults.keepVisiblePrefix(sermonResults,visible,snapshot.entries);
                    sermonPendingSnapshot=snapshot;sermonShownRevision=snapshot.revision;
                    sermonRefresh.setVisibility(View.VISIBLE);updateMore();updateStatus();
                    final ScrollView target=home.activeScroll();target.post(()->maybeExpand(target));return;
                }
                applySnapshot(snapshot,false);
            });
        });
    }
    private boolean visibleChanged(SermonCatalog.Snapshot snapshot){
        int visible=sermonItems.getChildCount(),desired=Math.min(sermonVisibleLimit,snapshot.entries.size());
        if(visible!=desired||sermonResults.size()<visible)return true;
        for(int i=0;i<visible;i++)if(!MergedSermons.sameEntry(sermonResults.get(i),snapshot.entries.get(i)))return true;
        return false;
    }
    private void applySnapshot(SermonCatalog.Snapshot snapshot,boolean returnToTop){
        if(snapshot==null||sermonItems==null)return;
        boolean changed=visibleChanged(snapshot);
        if(changed){
            for(int i=0;i<sermonItems.getChildCount();i++)home.forgetCard(sermonItems.getChildAt(i));
            sermonItems.removeAllViews();
        }
        sermonResults=snapshot.entries;sermonShownRevision=snapshot.revision;sermonPendingSnapshot=null;sermonTopicKinds=snapshot.topicKinds;
        if(changed){
            home.useContentTarget(sermonItems);
            try{for(int i=0;i<Math.min(sermonVisibleLimit,sermonResults.size());i++)home.addMergedSermon(sermonResults.get(i));}
            finally{home.useContentTarget(null);}
        }
        sermonRefresh.setVisibility(View.GONE);updateMore();updateStatus();
        if(returnToTop)home.activeScroll().smoothScrollTo(0,0);
        else{final ScrollView target=home.activeScroll();target.post(()->maybeExpand(target));}
    }
    private void updateStatus(){
        if(sermonStatus==null||!"sermons".equals(home.screenMode()))return;
        SermonCatalogSync sync=sermonCatalogSync;
        boolean publisherLoading="loading".equals(publisherState)||"cached".equals(publisherState);
        if(sync==null){
            setStatusText(catalogInitFailed?"예배 목록을 열지 못했어요. 다시 시도해 주세요.":"");
            if(sermonProgress!=null)sermonProgress.setVisibility(catalogInitFailed?View.GONE:View.VISIBLE);
            if(sermonRetry!=null)sermonRetry.setVisibility(catalogInitFailed?View.VISIBLE:View.GONE);
            updateMore();
            return;
        }
        boolean complete=sync.catalog().isComplete(),running=sync.isRunning(),failed=sync.hasFailed();
        // Only errors and empty results stay as text; counts and "checking" become the bar.
        String message="";
        if(sermonResults.isEmpty()&&complete&&!running&&!failed)message="선택한 조건에 맞는 예배가 없어요.";
        if(failed)message+=(message.isEmpty()?"":"\n")+"일부 목록을 확인하지 못했어요.";
        if(sync.hasStorageError())message+=(message.isEmpty()?"":"\n")+"목록을 휴대폰에 저장하지 못했어요.";
        setStatusText(message);
        if(sermonProgress!=null)sermonProgress.setVisibility(
            (!failed&&(!complete||running))||publisherLoading?View.VISIBLE:View.GONE);
        if(sermonRetry!=null)sermonRetry.setVisibility((failed||sync.hasStorageError())&&!running?View.VISIBLE:View.GONE);
        updateMore();
    }
    private void setStatusText(String message){
        if(sermonStatus==null)return;
        if(!TextUtils.equals(sermonStatus.getText(),message))sermonStatus.setText(message);
        sermonStatus.setVisibility(message.isEmpty()?View.GONE:View.VISIBLE);
    }
    private void showMore(){
        if(sermonItems==null||sermonResults==null)return;
        sermonVisibleLimit=Math.min(sermonResults.size(),sermonVisibleLimit+20);
        home.useContentTarget(sermonItems);
        try{while(sermonItems.getChildCount()<Math.min(sermonVisibleLimit,sermonResults.size())){
            int before=sermonItems.getChildCount();home.addMergedSermon(sermonResults.get(before));
            if(sermonItems.getChildCount()==before)break;
        }}
        finally{home.useContentTarget(null);}
        updateMore();
    }
    private void updateMore(){
        if(sermonMore==null||sermonItems==null||sermonResults==null)return;
        int hidden=Math.max(0,sermonResults.size()-sermonItems.getChildCount());
        String moreLabel="말씀 더 보기";
        if(!TextUtils.equals(sermonMore.getText(),moreLabel))sermonMore.setText(moreLabel);
        sermonMore.setVisibility(hidden>0?View.VISIBLE:View.GONE);
        if(sermonTailStatus!=null&&sermonTailRetry!=null){
            SermonCatalogSync sync=sermonCatalogSync;
            boolean atEnd=hidden==0&&sermonItems.getChildCount()>0&&sync!=null;
            boolean running=atEnd&&sync.isRunning(),failed=atEnd&&!running&&sync.hasFailed();
            boolean complete=atEnd&&!running&&!failed&&sync.catalog().isComplete();
            String message=failed?"일부 목록을 확인하지 못했어요.":"";
            if(sermonTailSpinner!=null)sermonTailSpinner.setVisibility(running?View.VISIBLE:View.GONE);
            if(!TextUtils.equals(sermonTailStatus.getText(),message))sermonTailStatus.setText(message);
            sermonTailStatus.setVisibility(message.isEmpty()?View.GONE:View.VISIBLE);
            sermonTailRetry.setVisibility(failed?View.VISIBLE:View.GONE);
        }
    }
    private static synchronized SermonCatalogSync obtainCatalog(File files,File cache,String account){
        try{
            byte[] digest=java.security.MessageDigest.getInstance("SHA-256").digest(account.getBytes(StandardCharsets.UTF_8));
            StringBuilder name=new StringBuilder();
            for(byte b:digest){int n=b&255;name.append(Character.forDigit(n>>>4,16)).append(Character.forDigit(n&15,16));}
            File index=new File(new File(files,"sermon_catalog"),name+".bin");String key=index.getAbsolutePath();
            SermonCatalogSync sync=CATALOG_SESSIONS.get(key);
            if(sync==null){
                sync=new SermonCatalogSync(new SermonCatalog(index),new SermonSources(account,cache),System::currentTimeMillis);
                CATALOG_SESSIONS.put(key,sync);
            }
            return sync;
        }catch(Exception impossible){throw new IllegalStateException("예배 목록을 준비하지 못했습니다",impossible);}
    }
    private int dp(float n){return AppleStyle.dp(home,n);}
    private TextView text(String msg,int sp,int color,boolean strong){
        return AppleStyle.label(home,msg,sp,color,strong);
    }
    private LinearLayout column(){
        LinearLayout l=new LinearLayout(home);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }
    private LinearLayout row(){
        LinearLayout l=new LinearLayout(home);
        l.setGravity(Gravity.CENTER_VERTICAL);
        l.setOrientation(LinearLayout.HORIZONTAL);
        return l;
    }
    private Button button(String title){return AppleStyle.button(home,title,false);}
    private LinearLayout.LayoutParams verticalSpace(int top,int bottom){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);p.bottomMargin=dp(bottom);
        return p;
    }
}
