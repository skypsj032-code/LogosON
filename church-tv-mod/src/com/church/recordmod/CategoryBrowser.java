package com.church.recordmod;

import android.widget.Button;
import org.json.JSONArray;
import org.json.JSONObject;

/** Category lists and the replay page. Home only opens them. */
final class CategoryBrowser {
    private final MobileHomeActivity home;
    CategoryBrowser(MobileHomeActivity home){ this.home=home; }

    void show(String title,String key,boolean fromHome){
        // choose("worship"/"praise"/etc.) has already created the new page.
        // A second transition here would slide in an empty intermediate screen.
        boolean pageAlreadyPrepared=MobileHomeActivity.isBrowseMode(home.screenMode())
            && !"category".equals(home.screenMode());
        if(fromHome)home.setBrowseBack("home");
        else if(!MobileHomeActivity.isBrowseMode(home.screenMode()))home.setBrowseBack("more");
        home.clearBackTimer();
        home.bumpGeneration();
        home.assignScreen("category");
        home.setCatalogKey(key);
        home.setCategoryTitle(title);
        home.resetPage();
        if(!pageAlreadyPrepared)home.transitionContent(true);
        home.rebuildTabs();
        fetch(title,key,1,false);
    }

    void fetch(String title,String key,int number,boolean append){
        final int requestId=home.pageGeneration();
        if(!append){home.homePage().removeAllViews();home.loading(title);}
        final String endpoint="tv_list.php?mt="+home.encoded(home.accountId())+"&pg="+number+"&key="+home.encoded(key);
        home.pageWorkers().execute(()->{
            try{
                final JSONArray items=new JSONArray(home.request(endpoint));
                home.uiHandler().post(()->{
                    if(requestId!=home.pageGeneration()||home.isFinishing())return;
                    if(!append){home.homePage().removeAllViews();home.pageHeading(title,"설교·찬양 영상 목록");addYbsSubcategoryButton(key);}
                    if(items.length()==0 && number==1){home.error("이 분류에는 영상이 없어요.",()->show(title,key,false));return;}
                    for(int i=0;i<items.length();i++){
                        JSONObject v=items.optJSONObject(i);if(v!=null)home.addVideo(v,key,items,i);
                    }
                    if(!append)LogosMotion.reveal(home.homePage());
                    if(items.length()>0){
                        final Button more=home.button("영상 더 불러오기");
                        home.homePage().addView(more,home.verticalSpace(9,14));
                        more.setOnClickListener(v->{
                            home.homePage().removeView(more);
                            fetch(title,key,number+1,true);
                        });
                    }
                });
            }catch(Exception failure){
                home.uiHandler().post(()->{
                    if(requestId!=home.pageGeneration()||home.isFinishing())return;
                    if(!append){home.homePage().removeAllViews();home.pageHeading(title,"영상 목록");addYbsSubcategoryButton(key);}
                    home.error("영상 목록을 불러오지 못했어요. 다시 시도해 주세요.",()->fetch(title,key,number,append));
                });
            }
        });
    }

    private void addYbsSubcategoryButton(String key){
        YbsCatalog.Group group=YbsCatalog.group(key);
        if(group==null)return;
        Button details=home.button("YBSTV 세부 분류 보기");
        AppleStyle.rowButton(details);
        LogosIcons.end(details,LogosIcons.Icon.CHEVRON);
        android.widget.LinearLayout card=AppleStyle.card(home);
        card.addView(details,new android.widget.LinearLayout.LayoutParams(-1,-2));
        home.homePage().addView(card,home.verticalSpace(0,12));
        details.setOnClickListener(v->home.openYbsGroup(group.key));
    }

    void showReplay(){
        home.async("tv_review.php?mt="+home.encoded(home.accountId())+"&pg=1&list_qty=50","다시보기",
          value->{
              home.pageHeading("다시보기","놓친 방송과 예전 프로그램을 다시 볼 수 있어요");
              JSONArray arr=new JSONArray(value);
              int count=0;
              for(int i=0;i<arr.length();i++){
                  JSONObject group=arr.optJSONObject(i);
                  if(group==null)continue;
                  JSONArray videos=home.flatten(group.optJSONArray("items")==null?
                      new JSONArray():group.optJSONArray("items"));
                  for(int j=0;j<videos.length();j++){
                      JSONObject item=videos.optJSONObject(j);
                      if(item!=null){home.addVideo(item,"R000",videos,j);count++;}
                  }
              }
              if(count==0)home.error("다시보기 영상이 없어요.",this::showReplay);
          },this::showReplay);
    }
}
