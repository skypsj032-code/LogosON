package com.church.recordmod;

import android.content.Intent;
import android.graphics.drawable.GradientDrawable;
import android.os.Handler;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import java.util.concurrent.ExecutorService;

/** One sermon or broadcast row: poster, title, download, and resume. */
final class HomeVideoCards {
    static final class Resume {
        final String content,alternate,url,date,name;
        Resume(String content,String alternate,String url,String date,String name){
            this.content=content;this.alternate=alternate;this.url=url;this.date=date;this.name=name;
        }
    }
    private static final class DownloadBinding {
        final Button button;final String title,date,url,content,alternate;
        final boolean audio;
        DownloadBinding(Button button,String title,String date,String url,String content,String alternate,boolean audio){
            this.button=button;this.title=title;this.date=date;this.url=url;this.content=content;this.alternate=alternate;
            this.audio=audio;
        }
    }
    private final MobileHomeActivity home;
    private final List<DownloadBinding> downloadButtons=new ArrayList<>();
    private boolean downloadRefreshPending;
    private final Runnable refreshDownloadLabels=this::refreshDownloads;
    HomeVideoCards(MobileHomeActivity home){this.home=home;}
    void clear(){downloadButtons.clear();}
    void add(JSONObject item,String key,JSONArray group,int index){
        add(item,key,()->home.openListedVideo(item,key,group,index));
    }
    void add(JSONObject item,String key,Runnable customAction){
        add(item,key,customAction,null);
    }
    void add(JSONObject item,String key,Runnable customAction,Runnable customDownload){
        add(item,key,customAction,customDownload,null);
    }
    void add(final JSONObject item,String key,Runnable customAction,Runnable customDownload,Runnable customAudio){
        final String url=item.optString("url","");
        final String name=item.optString("title","영상");
        final String offlineDate=item.optString("offline_date",item.optString("date",""));
        final String content=item.optString("offline_id",""),alternate=item.optString("offline_alt","");
        if(url.isEmpty())return;
        LinearLayout card=column();
        boolean largerText=home.getResources().getConfiguration().fontScale>=1.35f;
        card.setPadding(0,0,0,dp(4));
        card.setClipToOutline(true);
        card.setBackground(AppleStyle.cardBackground(home));
        AppleStyle.styleCardElevation(card);
        card.setTag(new Resume(content,alternate,url,offlineDate,name));
        LinearLayout playTarget=column();
        playTarget.setFocusable(true);playTarget.setContentDescription(name+" "+item.optString("date","")+" 재생");
        if(android.os.Build.VERSION.SDK_INT>=23){
            playTarget.setForeground(new android.graphics.drawable.RippleDrawable(
                android.content.res.ColorStateList.valueOf(AppleStyle.isDark()?0x26ffffff:0x161c1917),
                null,new android.graphics.drawable.ColorDrawable(android.graphics.Color.WHITE)));
        }
        card.addView(playTarget,new LinearLayout.LayoutParams(-1,-2));
        ImageView photo=new ImageView(home);
        photo.setScaleType(ImageView.ScaleType.CENTER_CROP);
        photo.setBackgroundColor(AppleStyle.CONTROL);
        photo.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        int cardWidth=Math.min(home.getResources().getDisplayMetrics().widthPixels,dp(520))-dp(32);
        int poster=Math.max(dp(largerText?196:176),Math.min(dp(236),cardWidth*9/16));
        LinearLayout.LayoutParams imageSize=new LinearLayout.LayoutParams(-1,poster);
        playTarget.addView(photo,imageSize);
        home.loadImage(photo,item.optString("thumbnail",""),Math.max(poster,home.getResources().getDisplayMetrics().widthPixels));
        LinearLayout info=column();
        info.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        playTarget.addView(info,new LinearLayout.LayoutParams(-1,-2));
        info.setPadding(dp(14),dp(12),dp(14),dp(8));
        TextView title=AppleStyle.label(home,name,16,AppleStyle.INK,true);
        title.setMaxLines(2);
        title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        info.addView(title,new LinearLayout.LayoutParams(-1,-2));
        TextView date=text(item.optString("date",""),12,AppleStyle.SECONDARY,false);
        LinearLayout meta=row();
        meta.setGravity(Gravity.CENTER_VERTICAL);
        meta.setPadding(0,dp(4),0,0);
        meta.addView(date,new LinearLayout.LayoutParams(0,-2,1));
        info.addView(meta,new LinearLayout.LayoutParams(-1,-2));
        String topicLabel=item.optString("topic_label","");
        if(!topicLabel.isEmpty()){
            playTarget.setContentDescription(name+" "+topicLabel+" "+item.optString("date","")+" 재생");
            TextView match=text(topicLabel,12,AppleStyle.SECONDARY,false);match.setPadding(0,dp(4),0,0);info.addView(match);
        }
        LinearLayout actionRow=actionRow(info);
        if(customDownload!=null||url.startsWith("https://")||url.startsWith("http://")){
            LinearLayout actions=card;
            if(customAudio!=null){
                actions=largerText?column():row();
                actions.setPadding(dp(14),0,dp(14),dp(8));
                card.addView(actions,verticalSpace(4,0));
            }
            Button download=bindDownload(customAudio!=null?actions:actionRow,name,offlineDate,url,content,alternate,false,customAudio!=null);
            if(customAudio==null){
                download.setMinimumHeight(dp(38));
                download.setGravity(Gravity.CENTER);
                LinearLayout.LayoutParams size=new LinearLayout.LayoutParams(-2,dp(40));
                download.setLayoutParams(size);
                actionRow.setVisibility(View.VISIBLE);
            }
            download.setOnClickListener(v->playSavedOr(content,name,alternate,offlineDate,url,false,()->{
                if(customDownload!=null)customDownload.run();
                else download(url,name,offlineDate,item.optString("thumbnail",""),content,alternate);
            }));
            if(customAudio!=null){
                Button audio=bindDownload(actions,name,offlineDate,url,content,alternate,true,true);
                LinearLayout.LayoutParams size=(LinearLayout.LayoutParams)audio.getLayoutParams();
                if(largerText)size.topMargin=dp(6);else size.leftMargin=dp(8);
                audio.setOnClickListener(v->playSavedOr(content,name,alternate,offlineDate,url,true,customAudio));
            }
        }
        home.resultsParent().addView(card,verticalSpace(0,12));
        playTarget.setOnClickListener(v->playSavedOr(content,name,alternate,offlineDate,url,false,()->
            confirmResume(content,name,alternate,offlineDate,url,()->{
                if(customAction!=null)customAction.run();
            })));
        if(SermonPlaybackResume.read(home,SermonPlaybackResume.key(content,alternate,url,offlineDate))>0)
            attachResumeChip(info,new Resume(content,alternate,url,offlineDate,name),
                item.optString("thumbnail",""));
    }
    void refreshResumeChips(){
        refreshResumeChipsIn(home.sermonList());
        refreshResumeChipsIn(home.searchList());
        if(home.forcedContent()==null)refreshResumeChipsIn(home.homePage());
    }
    private void refreshResumeChipsIn(android.view.ViewGroup parent){
        if(parent==null)return;
        for(int i=0;i<parent.getChildCount();i++){
            View child=parent.getChildAt(i);
            if(child.getTag() instanceof Resume){
                Resume meta=(Resume)child.getTag();
                if(SermonPlaybackResume.read(home,SermonPlaybackResume.key(meta.content,meta.alternate,meta.url,meta.date))>0){
                    LinearLayout info=findVideoCardInfo(child);
                    if(info!=null&&!hasResumeChip(info))attachResumeChip(info,meta,"");
                }
            }else if(child instanceof android.view.ViewGroup){
                refreshResumeChipsIn((android.view.ViewGroup)child);
            }
        }
    }
    private LinearLayout findVideoCardInfo(View card){
        if(!(card instanceof LinearLayout))return null;
        LinearLayout row=(LinearLayout)card;
        if(row.getChildCount()==0)return null;
        View playTarget=row.getChildAt(0);
        if(!(playTarget instanceof LinearLayout))return null;
        LinearLayout target=(LinearLayout)playTarget;
        if(target.getChildCount()<2)return null;
        View info=target.getChildAt(1);
        return info instanceof LinearLayout?(LinearLayout)info:null;
    }
    private static final String ACTION_ROW_TAG="logos_card_actions";
    private static final String RESUME_CHIP_TAG="logos_resume_chip";
    /** One action row per card: [▶ 이어듣기][⬇ 영상 받기], created once. */
    private LinearLayout actionRow(LinearLayout info){
        View existing=info.findViewWithTag(ACTION_ROW_TAG);
        if(existing instanceof LinearLayout)return (LinearLayout)existing;
        LinearLayout actions=row();
        actions.setTag(ACTION_ROW_TAG);
        actions.setGravity(Gravity.CENTER_VERTICAL);
        actions.setPadding(0,dp(10),0,0);
        actions.setVisibility(View.GONE);
        info.addView(actions,new LinearLayout.LayoutParams(-1,-2));
        return actions;
    }
    private boolean hasResumeChip(LinearLayout info){
        return info.findViewWithTag(RESUME_CHIP_TAG)!=null;
    }
    private void attachResumeChip(LinearLayout info,Resume meta,String thumbnail){
        // Idempotent: rebinding/refresh never adds a second chip.
        if(hasResumeChip(info))return;
        Button resumeChip=button("이어듣기");
        resumeChip.setTag(RESUME_CHIP_TAG);
        resumeChip.setTextSize(13.5f);
        resumeChip.setMinHeight(dp(38));
        resumeChip.setMinimumHeight(dp(38));
        resumeChip.setPadding(dp(14),0,dp(14),0);
        resumeChip.setTextColor(AppleStyle.ACCENT);
        resumeChip.setContentDescription(meta.name+" 이어듣기");
        resumeChip.setBackground(AppleStyle.pressable(home,AppleStyle.softAccentBackground(home,AppleStyle.BUTTON)));
        LogosIcons.start(resumeChip,LogosIcons.Icon.PLAY);
        LinearLayout chipRow=actionRow(info);
        LinearLayout.LayoutParams chipSize=new LinearLayout.LayoutParams(-2,dp(40));
        chipSize.setMarginEnd(dp(8));
        chipRow.addView(resumeChip,0,chipSize);
        chipRow.setVisibility(View.VISIBLE);
        final String key=SermonPlaybackResume.key(meta.content,meta.alternate,meta.url,meta.date);
        resumeChip.setOnClickListener(v->home.openStream(meta.url,meta.name,meta.date,thumbnail,
            meta.content,meta.alternate,key));
    }
    private void confirmResume(String content,String title,String alternate,String date,String url,Runnable play){
        String key=SermonPlaybackResume.key(content,alternate,url,date);
        if(SermonPlaybackResume.read(home,key)<=0){play.run();return;}
        AppleStyle.dialogBuilder(home,title)
            .setMessage("이전에 듣던 위치가 있어요.")
            .setNegativeButton("처음부터",(dialog,which)->{SermonPlaybackResume.clear(home,key);play.run();})
            .setPositiveButton("이어듣기",(dialog,which)->
                home.openStream(url,title,date,null,content,alternate,key))
            .show();
    }
    private Button bindDownload(LinearLayout parent,String name,String date,String url,String content,
                                String alternate,boolean audio,boolean split){
        String label=audio?"음성 받기":"영상 받기";
        Button action=button(label);action.setTextSize(13.5f);
        action.setTextColor(AppleStyle.INK);
        action.setGravity(Gravity.CENTER);
        LogosIcons.start(action,LogosIcons.Icon.DOWNLOAD);
        action.setContentDescription(name+" "+label);
        action.setMinWidth(0);action.setMinimumWidth(0);
        action.setMinHeight(dp(38));action.setMinimumHeight(dp(38));
        action.setPadding(dp(14),0,dp(14),0);
        action.setBackground(AppleStyle.pressable(home,AppleStyle.subCardBackground(home,AppleStyle.BUTTON)));
        parent.addView(action,split&&parent.getOrientation()==LinearLayout.HORIZONTAL?
            new LinearLayout.LayoutParams(0,dp(40),1):new LinearLayout.LayoutParams(-2,dp(40)));
        downloadButtons.add(new DownloadBinding(action,name,date,url,content,alternate,audio));
        Handler handler=home.uiHandler();
        handler.removeCallbacks(refreshDownloadLabels);handler.postDelayed(refreshDownloadLabels,150);
        return action;
    }
    void download(String url,String title,String date){
        download(url,title,date,"");
    }
    void download(String url,String title,String date,String thumbnail){
        download(url,title,date,thumbnail,"","");
    }
    void download(String url,String title,String date,String thumbnail,String content,String alternate){
        download(url,title,date,thumbnail,content,alternate,false);
    }
    void download(String url,String title,String date,String thumbnail,String content,String alternate,boolean audio){
        Toast.makeText(home,OfflineDownloadService.request(home,url,title,date,thumbnail,content,alternate,audio),Toast.LENGTH_LONG).show();
        refreshDownloads();
    }
    void forget(View card){
        Iterator<DownloadBinding> iterator=downloadButtons.iterator();
        while(iterator.hasNext()){
            android.view.ViewParent parent=iterator.next().button.getParent();
            while(parent instanceof View&&parent!=card)parent=parent.getParent();
            if(parent==card)iterator.remove();
        }
    }
    void refreshDownloads(){
        if(downloadButtons.isEmpty()||downloadRefreshPending)return;
        downloadRefreshPending=true;
        final int pageGeneration=home.pageGeneration();
        final List<DownloadBinding> bindings=new ArrayList<>(downloadButtons);
        ExecutorService workers=home.pageWorkers();
        workers.execute(()->{
            List<String> labels=new ArrayList<>();
            try{
                List<OfflineQueue.Job> jobs=OfflineJobs.list(home);
                List<OfflineStore.Item> saved=OfflineStore.list(home);
                for(DownloadBinding binding:bindings){
                    String label=binding.audio?"음성 받기":"영상 받기";
                    for(OfflineStore.Item item:saved){
                        if(OfflineIdentity.matches(item.identity,item.title,item.date,binding.content,binding.title,
                            binding.alternate,binding.date,binding.url,binding.audio)){
                            label="저장본 재생";break;
                        }
                    }
                    if(!label.equals("저장본 재생"))for(OfflineQueue.Job job:jobs)if(
                        OfflineIdentity.matches(job.id,job.title,job.date,binding.content,binding.title,binding.alternate,binding.date,binding.url,binding.audio)){
                        label="downloading".equals(job.state)?"저장 중":
                            "waiting".equals(job.state)?"대기 중":"다시 시도";break;
                    }
                    labels.add(label);
                }
            }catch(Exception error){AppLog.w("LogosboxOffline","Cannot refresh download states",error);}
            home.uiHandler().post(()->{
                downloadRefreshPending=false;
                if(pageGeneration!=home.pageGeneration()||home.isFinishing())return;
                for(int i=0;i<Math.min(bindings.size(),labels.size());i++){
                    DownloadBinding binding=bindings.get(i);String label=labels.get(i);
                    String screen=home.screenMode();
                    String kind=("search".equals(screen)||"ybs_search".equals(screen))?(binding.audio?"음성 ":"영상 "):"";
                    binding.button.setText(kind+label);binding.button.setContentDescription(binding.title+" "+kind+label);
                    LogosIcons.start(binding.button,"저장본 재생".equals(label)?LogosIcons.Icon.PLAY:LogosIcons.Icon.DOWNLOAD);
                }
                if(downloadButtons.size()!=bindings.size())home.uiHandler().post(refreshDownloadLabels);
            });
        });
    }
    private void playSavedOr(String content,String title,String alternate,String date,String url,boolean audio,Runnable fallback){
        final int job=home.pageGeneration();
        home.savedLookup().execute(()->{
            OfflineStore.Item saved=OfflineStore.findSermon(home,content,title,alternate,date,url,audio);
            home.uiHandler().post(()->{
                if(job!=home.pageGeneration()||home.isFinishing())return;
                if(saved==null){fallback.run();return;}
                Intent intent=new Intent(home,RecordedMediaActivity.class);
                intent.putExtra(RecordedMediaActivity.EXTRA_MEDIA_URI,saved.uri().toString());
                intent.putExtra(RecordedMediaActivity.EXTRA_MIME,saved.mime);
                intent.putExtra(RecordedMediaActivity.EXTRA_FILENAME,saved.title);
                intent.putExtra(RecordedMediaActivity.EXTRA_FROM_HOME_LIBRARY,true);
                intent.setData(saved.uri());intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                LogosMotion.start(home,intent);
            });
        });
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
    private GradientDrawable bg(int color,int radius){
        return AppleStyle.rounded(home,color,radius);
    }
    private Button button(String title){
        return AppleStyle.button(home,title,false);
    }
    private LinearLayout.LayoutParams verticalSpace(int top,int bottom){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);p.bottomMargin=dp(bottom);
        return p;
    }
}
