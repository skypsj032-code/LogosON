package com.church.recordmod;

import android.app.Activity;
import android.os.Build;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import org.json.JSONArray;
import org.json.JSONObject;

/** Video search for the home screen and the search tab. */
final class HomeVideoSearch {
    private static final String VIDEO_SEARCH_HISTORY="video_search_history";
    private final MobileHomeActivity home;
    private final Runnable searchTrendsPoll=this::refreshSearchTrends;
    private MergedSermons globalFeed;
    private String globalQuery="", globalGroup="";
    private boolean globalLoading, globalMore, shareSearch;
    private final java.util.Map<String,View> globalResults=new java.util.HashMap<>();
    private LinearLayout globalItems, trendsList, searchRecentPanel;
    private TextView globalStatus;
    private Button globalNext;
    private EditText trendsField, searchRecentField;
    HomeVideoSearch(MobileHomeActivity home){ this.home=home; }
    String query(){ return globalQuery; }
    String group(){ return globalGroup; }
    void restore(String query, String group){
        globalQuery=query==null?"":query;
        globalGroup=group==null?"":group;
    }
    void closeFeed(){
        if(globalFeed!=null){ globalFeed.close(); globalFeed=null; }
    }
    void pollTrends(){
        home.uiHandler().removeCallbacks(searchTrendsPoll);
        home.uiHandler().post(searchTrendsPoll);
    }
    void stopTrends(){ home.uiHandler().removeCallbacks(searchTrendsPoll); }
    LinearLayout items(){ return globalItems; }
    LinearLayout recentPanel(){ return searchRecentPanel; }
    EditText recentField(){ return searchRecentField; }
    EditText videoSearchField(String hint,String value){
        EditText field=new EditText(home);
        field.setSingleLine(true);
        field.setTextColor(AppleStyle.INK);
        field.setHintTextColor(AppleStyle.TERTIARY);
        field.setTextSize(15);
        field.setHint(hint);field.setText(value);
        field.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(100)});
        field.setPadding(home.dp(14),0,home.dp(14),0);
        field.setBackground(AppleStyle.bordered(home,AppleStyle.SURFACE,AppleStyle.INPUT));
        field.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH);
        field.setContentDescription(hint);
        return field;
    }
    void addVideoSearchSubmit(LinearLayout box,EditText field){
        Button go=home.button("검색");
        go.setContentDescription("검색 실행");
        android.graphics.drawable.GradientDrawable goBg=AppleStyle.rounded(home,AppleStyle.SOFT_RED,AppleStyle.INPUT);
        goBg.setStroke(Math.max(1,home.dp(1)),AppleStyle.CARD_BORDER);
        go.setBackground(AppleStyle.pressable(home,goBg));
        go.setTextColor(AppleStyle.ACCENT);
        go.setMinHeight(home.dp(46));
        go.setMinimumHeight(home.dp(46));
        go.setPadding(home.dp(16),0,home.dp(16),0);
        LinearLayout.LayoutParams goParams=new LinearLayout.LayoutParams(-2,home.dp(46));
        goParams.leftMargin=home.dp(8);
        box.addView(go,goParams);
        Runnable search=()->submitVideoSearch(field,field.getText().toString());
        go.setOnClickListener(v->search.run());
        field.setOnEditorActionListener((v,action,event)->{search.run();return true;});
    }
    void renderSearch(){
        home.homePage().setFocusableInTouchMode(true);
        if(globalQuery.isEmpty())home.homePage().requestFocus();
        home.pageHeading("영상 검색","로고스박스와 YBSTV 영상을 함께 찾아요");
        LinearLayout searchColumn=home.column();
        LinearLayout box=home.row();
        EditText field=videoSearchField("검색어 입력",globalQuery);
        box.addView(field,new LinearLayout.LayoutParams(0,home.dp(46),1));
        if(!globalQuery.isEmpty()){
            Button reset=home.button("");AppleStyle.quietAction(reset,false);
            LogosIcons.start(reset,LogosIcons.Icon.CLOSE);reset.setContentDescription("검색어 지우기");
            reset.setPadding(home.dp(16),0,0,0);reset.setMinWidth(0);reset.setMinimumWidth(0);
            box.addView(reset,new LinearLayout.LayoutParams(home.dp(46),home.dp(46)));
            reset.setOnClickListener(v->resetVideoSearch());
        }
        addVideoSearchSubmit(box,field);
        searchColumn.addView(box,new LinearLayout.LayoutParams(-1,-2));
        searchRecentField=field;
        searchRecentPanel=addRecentSearches(searchColumn,field);
        home.homePage().addView(searchColumn,home.verticalSpace(4,8));
        home.syncSearchHistoryPanels();
        home.uiHandler().post(home::syncSearchHistoryPanels);
        LinearLayout filters=home.row();
        AppleStyle.segmentBar(filters);
        home.homePage().addView(filters,home.verticalSpace(0,8));
        for(String key:new String[]{"","B139","B140","B141"}){
            String name=key.isEmpty()?"전체":MobileHomeActivity.categoryTitle(key);
            Button filter=AppleStyle.segment(filters,name,key.equals(globalGroup));
            filter.setContentDescription(name+" 영상 필터");
            filter.setOnClickListener(v->{
                String query=VideoSearch.clean(field.getText().toString());
                if(key.equals(globalGroup)&&query.equals(globalQuery))return;
                globalGroup=key;
                InputMethodManager imm=(InputMethodManager)home.getSystemService(Activity.INPUT_METHOD_SERVICE);
                if(imm!=null)imm.hideSoftInputFromWindow(field.getWindowToken(),0);
                if(!query.isEmpty()){searchResults(query);return;}
                resetVideoSearch();
            });
        }
        home.uiHandler().removeCallbacks(searchTrendsPoll);
        trendsList=null;trendsField=null;
        if(globalQuery.isEmpty()&&!SearchTrends.endpoint(home).isEmpty())renderSearchTrends(field);
    }
    void resetVideoSearch(){
        home.bumpGeneration();
        if(globalFeed!=null){globalFeed.close();globalFeed=null;}
        globalQuery="";globalResults.clear();shareSearch=false;
        home.clearVideoCards();home.homePage().removeAllViews();renderSearch();
    }
    java.util.List<String> recentSearches(){
        java.util.List<String> entries=new java.util.ArrayList<>();
        try{
            JSONArray stored=new JSONArray(AppSettings.prefs(home).getString(VIDEO_SEARCH_HISTORY,"[]"));
            for(int i=0;i<stored.length();i++)entries.add(stored.getString(i));
        }catch(org.json.JSONException ignored){}
        return entries;
    }
    void saveRecentSearches(java.util.List<String> entries){
        AppSettings.prefs(home).edit().putString(VIDEO_SEARCH_HISTORY,new JSONArray(entries).toString()).apply();
    }
    void submitVideoSearch(EditText field,String input){
        submitVideoSearch(field,input,true);
    }
    void submitVideoSearch(EditText field,String input,boolean countForTrends){
        String query=VideoSearch.clean(input);
        boolean fromHome="home".equals(home.screenMode());
        if(query.isEmpty()&&!fromHome){Toast.makeText(home,"검색어를 입력해 주세요",Toast.LENGTH_SHORT).show();return;}
        if(!query.isEmpty()){
            java.util.List<String> entries=recentSearches();
            VideoSearch.remember(entries,query);saveRecentSearches(entries);
        }
        InputMethodManager imm=(InputMethodManager)home.getSystemService(Activity.INPUT_METHOD_SERVICE);
        if(imm!=null)imm.hideSoftInputFromWindow(field.getWindowToken(),0);
        if(fromHome){
            field.clearFocus();
            globalGroup="B139";globalQuery=query;
            home.chooseScreen("search");
        }else searchResults(query);
        shareSearch=!query.isEmpty()&&countForTrends&&!SearchTrends.endpoint(home).isEmpty();
        SearchTrends.participating(home);
    }
    void renderSearchTrends(EditText field){
        LinearLayout group=home.menuGroup(home.homePage());
        TextView heading=home.text("실시간 검색 순위",16,AppleStyle.INK,true);
        heading.setPadding(home.dp(16),home.dp(14),home.dp(16),0);group.addView(heading);
        TextView period=home.text("최근 24시간",12,AppleStyle.SECONDARY,false);
        period.setPadding(home.dp(16),home.dp(3),home.dp(16),home.dp(8));group.addView(period);
        trendsField=field;
        trendsList=home.column();group.addView(trendsList,new LinearLayout.LayoutParams(-1,-2));
        trendsList.addView(AppleStyle.spinner(home,"순위를 불러오는 중"));
        SearchTrends.participating(home);
        home.uiHandler().post(searchTrendsPoll);
    }
    void showTrendsMessage(LinearLayout list,String message){
        TextView status=AppleStyle.centerLabel(home,message,13,AppleStyle.SECONDARY,false);
        status.setPadding(home.dp(14),home.dp(8),home.dp(14),home.dp(8));
        list.addView(status,new LinearLayout.LayoutParams(-1,-2));
    }
    void refreshSearchTrends(){
        if(!home.isForeground()||!"search".equals(home.screenMode())||trendsList==null)return;
        final LinearLayout list=trendsList;
        final EditText field=trendsField;
        final String endpoint=SearchTrends.endpoint(home);
        home.pageWorkers().execute(()->{
            java.util.List<String> values=null;
            try{values=SearchTrends.read(endpoint);}catch(Exception ignored){}
            final java.util.List<String> terms=values;
            home.uiHandler().post(()->{
                if(!home.isForeground()||!"search".equals(home.screenMode())||list!=trendsList||home.isFinishing())return;
                list.removeAllViews();
                if(terms==null)showTrendsMessage(list,"지금 순위를 불러오지 못했어요");
                else if(terms.isEmpty())showTrendsMessage(list,"아직 집계된 검색어가 없어요");
                else for(int i=0;i<terms.size();i++){
                    if(i>0)AppleStyle.addDivider(list,16);
                    String term=terms.get(i);
                    Button action=home.button((i+1)+"   "+term);AppleStyle.rowButton(action);
                    action.setTextSize(14);
                    action.setMinimumHeight(home.dp(48));action.setMinHeight(home.dp(48));
                    action.setContentDescription((i+1)+"위 "+term+" 검색");
                    list.addView(action,new LinearLayout.LayoutParams(-1,home.dp(48)));
                    action.setOnClickListener(v->submitVideoSearch(field,term,false));
                }
                home.uiHandler().removeCallbacks(searchTrendsPoll);
                home.uiHandler().postDelayed(searchTrendsPoll,60000);
            });
        });
    }
    LinearLayout addRecentSearches(LinearLayout parent,EditText field){
        LinearLayout panel=home.column();
        panel.setVisibility(View.GONE);
        parent.addView(panel,new LinearLayout.LayoutParams(-1,-2));
        field.setOnFocusChangeListener((view,focused)->{
            if(focused){
                InputMethodManager keyboard=(InputMethodManager)home.getSystemService(Activity.INPUT_METHOD_SERVICE);
                if(keyboard!=null)keyboard.showSoftInput(field,InputMethodManager.SHOW_IMPLICIT);
            }
            home.uiHandler().post(home::syncSearchHistoryPanels);
        });
        field.setOnTouchListener((view,event)->{
            if(event.getAction()==MotionEvent.ACTION_UP){
                field.requestFocus();
                home.uiHandler().post(home::syncSearchHistoryPanels);
            }
            return false;
        });
        return panel;
    }
    void renderRecentSearches(LinearLayout panel,EditText field){
        panel.removeAllViews();
        java.util.List<String> entries=recentSearches();
        if(entries.isEmpty()){
            home.hideSearchHistoryPanel(panel);
            return;
        }
        LinearLayout group=home.menuGroup(panel);
        LinearLayout header=home.row();group.addView(header,new LinearLayout.LayoutParams(-1,-2));
        TextView title=home.text("최근 검색",14,AppleStyle.INK,true);
        title.setPaddingRelative(home.dp(12),0,0,0);
        if(Build.VERSION.SDK_INT>=28)title.setAccessibilityHeading(true);
        header.addView(title,new LinearLayout.LayoutParams(0,-2,1));
        Button clear=home.button("전체 삭제");AppleStyle.quietAction(clear,false);clear.setTextSize(13);
        header.addView(clear,new LinearLayout.LayoutParams(-2,home.dp(48)));
        clear.setOnClickListener(v->AppleStyle.dialogBuilder(home,"최근 검색을 모두 삭제할까요?")
            .setNegativeButton("취소",null).setPositiveButton("삭제",(dialog,which)->{
                saveRecentSearches(java.util.Collections.emptyList());renderRecentSearches(panel,field);
            }).show());
        for(String query:entries){
            LinearLayout line=home.row();group.addView(line,new LinearLayout.LayoutParams(-1,-2));
            Button reuse=home.button(query);AppleStyle.quietAction(reuse,false);reuse.setTextSize(14);
            reuse.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);reuse.setSingleLine(true);reuse.setEllipsize(TextUtils.TruncateAt.END);
            LogosIcons.start(reuse,LogosIcons.Icon.CLOCK);
            line.addView(reuse,new LinearLayout.LayoutParams(0,home.dp(48),1));
            reuse.setOnClickListener(v->{
                field.setText(query);
                submitVideoSearch(field,query);
            });
            Button remove=home.button("");AppleStyle.quietAction(remove,false);
            LogosIcons.start(remove,LogosIcons.Icon.CLOSE);remove.setContentDescription(query+" 검색 기록 삭제");
            remove.setPadding(home.dp(16),0,0,0);remove.setMinWidth(0);remove.setMinimumWidth(0);
            line.addView(remove,new LinearLayout.LayoutParams(home.dp(48),home.dp(48)));
            remove.setOnClickListener(v->{
                java.util.List<String> saved=recentSearches();
                VideoSearch.remove(saved,query);saveRecentSearches(saved);
                renderRecentSearches(panel,field);
            });
        }
    }
    void searchResults(String q){
        home.bumpGeneration();
        if(globalFeed!=null)globalFeed.close();
        globalQuery=q;globalResults.clear();globalLoading=false;globalMore=true;shareSearch=false;
        home.clearVideoCards();home.homePage().removeAllViews();renderSearch();
        globalStatus=AppleStyle.centerLabel(home,"로고스박스와 YBSTV에서 검색하고 있어요…",13,AppleStyle.SECONDARY,false);
        globalStatus.setContentDescription("검색 진행 상태");
        globalStatus.setPadding(home.dp(16),home.dp(5),home.dp(16),home.dp(8));
        home.homePage().addView(globalStatus,new LinearLayout.LayoutParams(-1,-2));
        globalItems=home.column();home.homePage().addView(globalItems,home.verticalSpace(0,4));
        globalNext=home.button("결과 더 보기");
        globalNext.setContentDescription("검색 결과 더 보기");
        globalNext.setVisibility(View.GONE);
        globalNext.setOnClickListener(v->loadMoreGlobalSearch(true));home.homePage().addView(globalNext,home.verticalSpace(6,14));
        home.uiHandler().post(home::syncSearchHistoryPanels);
        final YbsCatalog.Group group=YbsCatalog.group(globalGroup);
        final String folded=VideoSearch.fold(q);
        final String anchor=VideoSearch.anchor(q);
        MergedSermons.Filter titleMatches=entry->VideoSearch.fold(entry.title).contains(folded);
        java.util.List<MergedSermons.Source> sources=new java.util.ArrayList<>();
        MergedSermons.Source logos=number->searchLogos(q,group,number);
        // Category endpoints return the full category even when a query is supplied.
        sources.add(group==null?logos:MergedSermons.filtered(logos,titleMatches));
        sources.add(number->searchYbs(q,number));
        if(!anchor.isEmpty()){
            if(group==null)sources.add(MergedSermons.filtered(number->searchLogos(anchor,null,number),titleMatches));
            sources.add(MergedSermons.filtered(number->searchYbs(anchor,number),titleMatches));
        }
        MergedSermons.Filter category=group==null?null:entry->entry.source==MergedSermons.LOGOS||
            group.sections.contains(YbsCatalog.sectionForUrl(entry.detailUrl));
        globalFeed=new MergedSermons(sources,0,category,group!=null||!anchor.isEmpty());
        loadMoreGlobalSearch(false);
    }
    java.util.List<MergedSermons.Entry> searchLogos(String query,YbsCatalog.Group group,int number)throws Exception{
        JSONArray data=new JSONArray(home.request("tv_list.php?mt="+home.encoded(home.accountId())+"&pg="+number+
            "&key="+(group==null?"S000":group.key)+"&sw="+home.encoded(query)+"&list_qty="+(group==null?50:100)));
        java.util.List<MergedSermons.Entry> result=new java.util.ArrayList<>();
        for(int i=0;i<data.length();i++){
            JSONObject item=data.optJSONObject(i);if(item==null)continue;
            String url=item.optString("url",""),title=item.optString("title","");
            if(!url.isEmpty()&&!title.isEmpty())result.add(new MergedSermons.Entry(item.optString("seq",""),title,
                item.optString("date",""),item.optString("thumbnail",""),url,"",MergedSermons.LOGOS));
        }
        return result;
    }
    java.util.List<MergedSermons.Entry> searchYbs(String query,int number)throws Exception{
        String html=home.requestYbs(YbsCatalog.searchUrl(query,number),5000,8000);
        java.util.List<MergedSermons.Entry> result=new java.util.ArrayList<>();
        for(YbsCatalog.Video item:YbsCatalog.parseList(html,null)){
            YbsCatalog.Section section=YbsCatalog.sectionForUrl(item.pageUrl);
            result.add(new MergedSermons.Entry(YbsCatalog.sequence(item.pageUrl),item.title,item.date,item.thumbnail,
                "",item.pageUrl,MergedSermons.YBS,section==null?"":section.title));
        }
        return result;
    }
    void maybeExpandGlobalSearch(ScrollView target){
        if(target!=home.activeScroll()||!"search".equals(home.screenMode())||globalLoading||!globalMore||globalItems==null)return;
        View content=target.getChildAt(0);
        if(content!=null&&target.getHeight()>0&&target.getScrollY()+target.getHeight()>=content.getBottom()-home.dp(180))
            loadMoreGlobalSearch(false);
    }
    void loadMoreGlobalSearch(boolean retry){
        if(globalLoading||!globalMore||globalFeed==null||!"search".equals(home.screenMode()))return;
        globalLoading=true;globalNext.setEnabled(false);
        final int job=home.pageGeneration();final MergedSermons feed=globalFeed;
        home.pageWorkers().execute(()->{
            MergedSermons.Batch found=null;
            try{found=feed.next(20,null,()->job!=home.pageGeneration()||home.isFinishing(),retry);}
            catch(Exception error){AppLog.w("LogosboxSearch","Cannot search videos",error);}
            final MergedSermons.Batch batch=found;
            home.uiHandler().post(()->{
                if(job!=home.pageGeneration()||feed!=globalFeed||home.isFinishing()||!"search".equals(home.screenMode()))return;
                globalLoading=false;globalNext.setEnabled(true);
                if(batch==null){globalStatus.setText("검색하지 못했어요. 다시 시도해 주세요.");
                    globalNext.setText("다시 시도");globalNext.setVisibility(View.VISIBLE);return;}
                home.useContentTarget(globalItems);
                try{for(MergedSermons.Entry entry:batch.entries){
                    if(shareSearch){
                        String term=SearchTrends.publicTerm(entry.title,globalQuery);
                        if(!term.isEmpty()){
                            shareSearch=false;
                            final String endpoint=SearchTrends.endpoint(home);
                            home.pageWorkers().execute(()->{
                                try{SearchTrends.vote(home,endpoint,term);}catch(Exception ignored){}
                            });
                        }
                    }
                    View previous=globalResults.get(entry.identity());
                    int count=globalItems.getChildCount();
                    home.addMergedSermon(entry);
                    if(count==globalItems.getChildCount())continue;
                    View card=globalItems.getChildAt(count);
                    if(previous!=null){
                        int position=globalItems.indexOfChild(previous);
                        home.removeDownloadBindings(previous);globalItems.removeView(previous);
                        globalItems.removeView(card);globalItems.addView(card,position);
                    }
                    globalResults.put(entry.identity(),card);
                }}
                finally{home.useContentTarget(null);}
                globalMore=batch.more;
                String label=globalGroup.isEmpty()?"전체":MobileHomeActivity.categoryTitle(globalGroup);
                String status=label+" · "+globalResults.size()+"개";
                if(globalResults.isEmpty()&&!batch.more)status+=" · 검색 결과가 없어요";
                if(batch.failures>0)status+="\n일부 검색을 불러오지 못했어요. 다시 시도할 수 있어요.";
                else if(batch.initialPending)status+="\n다른 검색 결과도 확인하고 있어요.";
                globalStatus.setText(status);
                globalNext.setVisibility(batch.more?View.VISIBLE:View.GONE);
                globalNext.setText(batch.failures>0?"검색 계속하기 · 다시 시도":globalResults.isEmpty()?"계속 찾아보기":"결과 더 보기");
                if(batch.more&&batch.autoMore&&(batch.initialPending||batch.pagesChecked==0))
                    home.uiHandler().postDelayed(()->{if(job==home.pageGeneration())loadMoreGlobalSearch(false);},250);
                else if(batch.more&&batch.autoMore&&!globalResults.isEmpty()&&!batch.entries.isEmpty()){
                    final ScrollView target=home.activeScroll();target.post(()->maybeExpandGlobalSearch(target));
                }
            });
        });
    }
}
