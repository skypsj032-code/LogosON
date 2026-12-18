package com.church.recordmod;

import android.app.Activity;
import android.content.Intent;
import android.view.Gravity;
import android.os.Bundle;
import android.view.MotionEvent;
import android.view.View;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import org.json.JSONArray;
import org.json.JSONObject;

/** YBSTV lists. The home activity only opens this screen. */
final class YbsBrowser {
    private final MobileHomeActivity home;
    private String ybsSection="", ybsSearchQuery="";
    private boolean ybsOpening;
    YbsBrowser(MobileHomeActivity home){ this.home=home; }
    void save(Bundle out){
        out.putString("ybs_section", ybsSection);
        out.putString("ybs_search_query", ybsSearchQuery);
    }
    void restore(String section, String query){
        ybsSection=section==null?"":section;
        ybsSearchQuery=query==null?"":query;
    }
    void renderYbsIndex(){
        home.pageHeading("YBSTV 영상","원하는 분야를 선택해 방송 사이트의 세부 영상을 찾아보세요");
        Button search=AppleStyle.button(home,"YBSTV 영상 검색",true);
        LogosIcons.start(search,LogosIcons.Icon.SEARCH);
        home.homePage().addView(search,home.verticalSpace(1,13));
        search.setOnClickListener(v->showYbsSearch(""));
        for(YbsCatalog.Group group:YbsCatalog.groups()){
            LinearLayout card=home.column();
            card.setPadding(home.dp(16),home.dp(14),home.dp(16),home.dp(14));
            card.setBackground(AppleStyle.pressable(home,AppleStyle.cardBackground(home)));
            AppleStyle.styleCardElevation(card);
            card.setClickable(true);card.setFocusable(true);
            card.setContentDescription(group.title+" 영상 분류 열기");
            LinearLayout line=home.row();
            TextView title=home.text(group.title,16,AppleStyle.INK,true);
            line.addView(title,new LinearLayout.LayoutParams(0,-2,1));
            line.addView(LogosIcons.image(home,LogosIcons.Icon.CHEVRON,AppleStyle.TERTIARY),
                new LinearLayout.LayoutParams(home.dp(24),home.dp(24)));
            card.addView(line);
            TextView detail=home.text(group.description+" · "+group.sections.size()+"개 분류",12,AppleStyle.SECONDARY,false);
            detail.setPadding(0,home.dp(5),0,0);
            card.addView(detail);
            home.homePage().addView(card,home.verticalSpace(1,8));
            card.setOnClickListener(v->showYbsGroup(group.key));
        }
        Button site=home.button("YBSTV 홈페이지 열기");
        home.homePage().addView(site,home.verticalSpace(10,7));
        site.setOnClickListener(v->openWebsite("https://www.ybstv.com/main/main.html"));
        Button schedule=home.button("YBSTV 생방송 일정 보기");
        home.homePage().addView(schedule,home.verticalSpace(1,8));
        schedule.setOnClickListener(v->openWebsite("https://www.ybstv.com/page/live_web.html"));
    }
    void showYbsSearch(String query){
        home.setCatalogKey("");ybsSection="";
        ybsSearchQuery=query==null?"":query.trim();
        showYbsDetail("ybs_search");
    }
    void renderYbsSearchForm(String query){
        home.homePage().removeAllViews();
        home.pageHeading("YBSTV 영상 검색","예배·찬양·행사 등 전체 영상에서 검색해요");
        LinearLayout box=home.row();
        EditText field=new EditText(home);
        field.setSingleLine(true);field.setTextSize(15);
        field.setTextColor(AppleStyle.INK);field.setHintTextColor(AppleStyle.TERTIARY);
        field.setTypeface(AppleStyle.font(home,false));
        field.setHint("제목이나 검색어 입력");field.setText(query);
        field.setPadding(home.dp(14),0,home.dp(14),0);field.setBackground(AppleStyle.bordered(home,AppleStyle.SURFACE,AppleStyle.INPUT));
        LogosIcons.start(field,LogosIcons.Icon.SEARCH);
        android.graphics.drawable.Drawable searchIcon=field.getCompoundDrawablesRelative()[0];
        if(searchIcon!=null)searchIcon.mutate().setTint(AppleStyle.TERTIARY);
        field.setImeOptions(3);
        box.addView(field,new LinearLayout.LayoutParams(0,home.dp(46),1));
        Button go=home.button("검색");
        go.setBackground(AppleStyle.pressable(home,AppleStyle.softAccentBackground(home,AppleStyle.INPUT)));
        go.setTextColor(AppleStyle.ACCENT);
        go.setMinHeight(home.dp(46));go.setMinimumHeight(home.dp(46));
        go.setPadding(home.dp(16),0,home.dp(16),0);
        LinearLayout.LayoutParams size=new LinearLayout.LayoutParams(-2,home.dp(46));
        size.leftMargin=home.dp(8);box.addView(go,size);home.homePage().addView(box,home.verticalSpace(3,12));
        Runnable submit=()->{
            String value=field.getText().toString().trim();
            if(value.isEmpty()){Toast.makeText(home,"검색어를 입력해 주세요",Toast.LENGTH_SHORT).show();return;}
            InputMethodManager keyboard=(InputMethodManager)home.getSystemService(Activity.INPUT_METHOD_SERVICE);
            if(keyboard!=null)keyboard.hideSoftInputFromWindow(field.getWindowToken(),0);
            home.bumpGeneration();ybsSearchQuery=value;
            fetchYbsSearch(value,1,null);
        };
        go.setOnClickListener(v->submit.run());
        field.setOnEditorActionListener((v,action,event)->{submit.run();return true;});
    }
    void fetchYbsSearch(String query,int number,Button more){
        final int job=home.pageGeneration();
        final boolean append=number>1;
        if(!append){renderYbsSearchForm(query);home.loading("검색 결과");}
        else if(more!=null)more.setEnabled(false);
        home.pageWorkers().execute(()->{
            try{
                String html=home.requestYbs(YbsCatalog.searchUrl(query,number));
                final java.util.List<YbsCatalog.Video> videos=YbsCatalog.parseList(html,null);
                home.uiHandler().post(()->{
                    if(job!=home.pageGeneration()||home.isFinishing())return;
                    if(!append)renderYbsSearchForm(query);else if(more!=null)home.homePage().removeView(more);
                    if(videos.isEmpty()){
                        if(!append)home.error("검색 결과가 없거나 불러오지 못했어요.",null);
                        else Toast.makeText(home,"마지막 검색 결과까지 불러왔어요",Toast.LENGTH_SHORT).show();
                        if(!append)addYbsWebsiteButton(YbsCatalog.searchUrl(query,1));
                        return;
                    }
                    for(YbsCatalog.Video video:videos)addYbsVideo(video);
                    Button next=home.button("검색 결과 더 불러오기");
                    home.homePage().addView(next,home.verticalSpace(9,14));
                    next.setOnClickListener(v->fetchYbsSearch(query,number+1,next));
                });
            }catch(Exception failure){
                home.uiHandler().post(()->{
                    if(job!=home.pageGeneration()||home.isFinishing())return;
                    if(append){
                        if(more!=null)more.setEnabled(true);
                        Toast.makeText(home,"검색 결과를 더 불러오지 못했어요.",Toast.LENGTH_LONG).show();
                    }else{
                        renderYbsSearchForm(query);
                        home.error("YBSTV에 연결하지 못했어요.",()->fetchYbsSearch(query,1,null));
                        addYbsWebsiteButton(YbsCatalog.searchUrl(query,1));
                    }
                });
            }
        });
    }
    void showYbsGroup(String key){
        home.setCatalogKey(key);ybsSection="";
        showYbsDetail("ybs_group");
    }
    void showYbsSection(String groupKey,String code){
        home.setCatalogKey(groupKey);ybsSection=code;
        showYbsDetail("ybs_list");
    }
    void showYbsDetail(String mode){
        String validMode=validatedYbsMode(mode);
        if(!mode.equals(validMode)){home.chooseScreen(validMode,true);return;}
        home.bumpGeneration();home.assignScreen(mode);
        home.transitionContent(true);
        final int job=home.pageGeneration();
        home.uiHandler().post(()->{
            if(job!=home.pageGeneration()||home.isFinishing())return;
            home.rebuildTabs();
            renderYbsDetail();
        });
    }
    String validatedYbsMode(String mode){
        boolean list="ybs_list".equals(mode);
        if(!list&&!"ybs_group".equals(mode))return mode;
        YbsCatalog.Group group=YbsCatalog.group(home.catalogKey());
        if(group==null||(list&&!group.sections.contains(YbsCatalog.section(ybsSection))))return "ybstv";
        return mode;
    }
    void renderYbsDetail(){
        if("ybs_search".equals(home.screenMode())){
            if(ybsSearchQuery.isEmpty())renderYbsSearchForm("");
            else fetchYbsSearch(ybsSearchQuery,1,null);
            return;
        }
        YbsCatalog.Group group=YbsCatalog.group(home.catalogKey());
        if("ybs_list".equals(home.screenMode())){
            YbsCatalog.Section section=YbsCatalog.section(ybsSection);
            fetchYbsPage(group,section,1,null);
            return;
        }
        home.pageHeading(group.title+" 분류","YBSTV에서 보고 싶은 세부 항목을 선택하세요");
        LinearLayout menu=home.menuGroup();
        for(YbsCatalog.Section section:group.sections){
            home.addMenuAction(menu,section.title,LogosIcons.Icon.PLAY,()->showYbsSection(group.key,section.code))
                .setContentDescription(section.title+" 영상 목록");
        }
    }
    void fetchYbsPage(YbsCatalog.Group group,YbsCatalog.Section section,int number,Button more){
        final int job=home.pageGeneration();
        final boolean append=number>1;
        if(!append){
            home.homePage().removeAllViews();
            home.pageHeading(section.title,"YBSTV 영상 목록");
            home.loading("영상");
        }else if(more!=null)more.setEnabled(false);
        home.pageWorkers().execute(()->{
            try{
                String html=home.requestYbs(YbsCatalog.listUrl(section,number));
                final java.util.List<YbsCatalog.Video> videos=YbsCatalog.parseList(html,section.code);
                home.uiHandler().post(()->{
                    if(job!=home.pageGeneration()||home.isFinishing())return;
                    if(!append){home.homePage().removeAllViews();home.pageHeading(section.title,"YBSTV 영상 목록");}
                    else if(more!=null)home.homePage().removeView(more);
                    if(videos.isEmpty()){
                        if(!append)home.error("목록을 불러오지 못했거나 등록된 영상이 없어요.",()->fetchYbsPage(group,section,1,null));
                        else Toast.makeText(home,"마지막 영상까지 불러왔어요",Toast.LENGTH_SHORT).show();
                        if(!append)addYbsWebsiteButton(YbsCatalog.listUrl(section,1));
                        return;
                    }
                    for(YbsCatalog.Video video:videos)addYbsVideo(video);
                    Button next=home.button("영상 더 불러오기");
                    home.homePage().addView(next,home.verticalSpace(9,14));
                    next.setOnClickListener(v->fetchYbsPage(group,section,number+1,next));
                    if(!append)LogosMotion.reveal(home.homePage());
                });
            }catch(Exception failure){
                home.uiHandler().post(()->{
                    if(job!=home.pageGeneration()||home.isFinishing())return;
                    if(append){
                        if(more!=null)more.setEnabled(true);
                        Toast.makeText(home,"영상을 더 불러오지 못했어요. 다시 눌러 주세요.",Toast.LENGTH_LONG).show();
                    }else{
                        home.homePage().removeAllViews();home.pageHeading(section.title,"YBSTV 영상 목록");
                        home.error("YBSTV에 연결하지 못했어요.",()->fetchYbsPage(group,section,1,null));
                        addYbsWebsiteButton(YbsCatalog.listUrl(section,1));
                    }
                });
            }
        });
    }
    void addYbsWebsiteButton(String url){
        Button site=home.button("YBSTV에서 열기");
        home.homePage().addView(site,home.verticalSpace(4,8));
        site.setOnClickListener(v->openWebsite(url));
    }
    void openWebsite(String url){
        if(!YbsCatalog.isOfficialUrl(url))return;
        try{home.startActivity(new Intent(Intent.ACTION_VIEW,android.net.Uri.parse(url)));}
        catch(Exception ignored){Toast.makeText(home,"웹사이트를 열 수 없어요.",Toast.LENGTH_SHORT).show();}
    }
    void addYbsVideo(YbsCatalog.Video video){
        try{
            JSONObject item=new JSONObject();
            item.put("title",video.title);item.put("url",video.pageUrl);
            item.put("date",video.date);item.put("thumbnail",video.thumbnail);
            Runnable audio="ybs_search".equals(home.screenMode())?()->openYbsVideo(video,true,"","",true):null;
            home.addVideo(item,"",()->openYbsVideo(video,false),()->openYbsVideo(video,true),audio);
        }catch(Exception ignored){}
    }
    void openYbsVideo(YbsCatalog.Video video){openYbsVideo(video,false);}
    void openYbsVideo(YbsCatalog.Video video,boolean download){
        openYbsVideo(video,download,"","");
    }
    void openYbsVideo(YbsCatalog.Video video,boolean download,String content,String alternate){
        openYbsVideo(video,download,content,alternate,false);
    }
    void openYbsVideo(YbsCatalog.Video video,boolean download,String content,String alternate,boolean audio){
        if(ybsOpening)return;
        ybsOpening=true;
        final int job=home.pageGeneration();
        Toast.makeText(home,download?"받을 영상을 확인하고 있어요":"영상을 연결하고 있어요",Toast.LENGTH_SHORT).show();
        home.pageWorkers().execute(()->{
            String stream=null;
            try{stream=YbsCatalog.streamUrl(home.requestYbs(video.pageUrl));}catch(Exception ignored){}
            final String result=stream;
            home.uiHandler().post(()->{
                ybsOpening=false;
                if(job!=home.pageGeneration()||home.isFinishing())return;
                if(result!=null){if(download)home.startOfflineDownload(result,video.title,video.date,video.thumbnail,content,alternate,audio);
                    else home.openStream(result,video.title,video.date,video.thumbnail,content,alternate);}
                else AppleStyle.dialogBuilder(home,download?"파일을 받을 수 없어요":"영상 열기")
                    .setMessage(download?"이 영상은 앱에서 받을 수 없어요. YBSTV에서 시청할 수 있어요.":
                        "이 영상은 YBSTV 화면에서 확인할 수 있어요.")
                    .setNegativeButton("취소",null)
                    .setPositiveButton("YBSTV 열기",(dialog,which)->openWebsite(video.pageUrl))
                    .show();
            });
        });
    }
}
