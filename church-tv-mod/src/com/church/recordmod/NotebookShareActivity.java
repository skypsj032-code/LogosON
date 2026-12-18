package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.text.InputType;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.view.View;
import android.widget.Toast;

/** Device-owned file handoff; Google owns notebook choice, upload and slide generation. */
public final class NotebookShareActivity extends Activity {
    private static final int PICK_MEDIA=6412,SAVE_AUDIO=6413,PICK_LIBRARY=6414;
    private static final String DEFAULT_FILE_NAME="선택한 파일";
    private static final String NOTEBOOK_URL="notebooklm_target_url";
    private final Handler ui=new Handler(Looper.getMainLooper());
    private TextView status,targetLabel,fileLabel;
    private LinearLayout fileCard;
    private View choose;
    private Button library,resend,saveCopy,edit,cancel;
    private Uri source,ready;
    private String sourceName=DEFAULT_FILE_NAME,sourceMime="",readyName="",readyMime="";
    private long readyBytes=-1;
    private NotebookWorkService.Job job,rendered;
    private boolean resumed,sendWhenReady;
    private final Runnable jobTick=this::syncWork;
    private boolean renderedDark;
    private final MiniPlaybackShell miniPlayback=new MiniPlaybackShell(this);

    @Override public void onCreate(Bundle state){
        renderedDark=AppleStyle.prepare(this);super.onCreate(state);AppSettings.base(this);AppleStyle.window(this);build();
        if(state!=null){
            String s=state.getString("source"),r=state.getString("ready");
            source=s==null?null:Uri.parse(s);ready=r==null?null:Uri.parse(r);
            sourceName=state.getString("source_name",DEFAULT_FILE_NAME);sourceMime=state.getString("source_mime","");
            readyName=state.getString("ready_name","");readyMime=state.getString("ready_mime","");readyBytes=state.getLong("ready_bytes",-1);
            String message=state.getString("status","");if(!message.isEmpty())status.setText(message);
            refreshActions();
        }else if(getIntent()!=null&&getIntent().getData()!=null){
            Intent intent=getIntent();
            ui.post(()->prepareFromIntent(intent,true));
        }else restoreNotice(getIntent());
    }
    private int dp(int n){return AppleStyle.dp(this,n);}
    private LinearLayout.LayoutParams space(int top,int bottom){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);p.topMargin=dp(top);p.bottomMargin=dp(bottom);return p;
    }
    private TextView label(String value,int size,int color,boolean bold){return AppleStyle.label(this,value,size,color,bold);}
    private void build(){
        ScrollView scroll=new ScrollView(this);scroll.setFillViewport(true);scroll.setBackgroundColor(AppleStyle.CANVAS);
        LinearLayout page=new LinearLayout(this);page.setOrientation(LinearLayout.VERTICAL);page.setPadding(dp(16),dp(14),dp(16),dp(24));
        scroll.addView(page);
        LinearLayout shell=new LinearLayout(this);
        shell.setOrientation(LinearLayout.VERTICAL);
        shell.setBackgroundColor(AppleStyle.CANVAS);
        shell.addView(AppleStyle.screenHeader(this,"NotebookLM · 말씀 정리"),space(0,0));
        shell.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        miniPlayback.dock(shell);
        setContentView(shell);

        fileCard=AppleStyle.card(this);
        fileCard.setPadding(dp(16),dp(14),dp(16),dp(14));
        page.addView(fileCard,space(0,12));
        fileLabel=label("",15,AppleStyle.INK,true);
        fileCard.addView(fileLabel,space(0,5));
        status=label("",13,AppleStyle.SECONDARY,false);
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        fileCard.addView(status,space(0,0));
        status.setVisibility(View.GONE);
        status.addTextChangedListener(new android.text.TextWatcher(){
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){
                status.setVisibility(s.length()==0?View.GONE:View.VISIBLE);
                refreshFileCard();
            }
            public void afterTextChanged(android.text.Editable text){}
        });
        cancel=AppleStyle.button(this,"진행 취소",false);cancel.setOnClickListener(v->cancelWork());fileCard.addView(cancel,AppleStyle.fullWidth(this,12,0));
        resend=AppleStyle.button(this,"NotebookLM에 보내기",true);resend.setOnClickListener(v->sendReady());fileCard.addView(resend,AppleStyle.fullWidth(this,12,0));
        saveCopy=AppleStyle.button(this,"음성 파일을 직접 저장",false);saveCopy.setOnClickListener(v->chooseSaveLocation());page.addView(saveCopy,AppleStyle.fullWidth(this,0,8));
        edit=AppleStyle.button(this,"음성 구간 편집하기",false);edit.setOnClickListener(v->openEditor());page.addView(edit,AppleStyle.fullWidth(this,0,10));

        LinearLayout hero=AppleStyle.card(this);
        hero.setPadding(dp(16),dp(16),dp(16),dp(16));
        TextView heroTitle=label("설교 말씀을 바로 노트북으로",16,AppleStyle.INK,true);
        LogosIcons.pastelStart(heroTitle,LogosIcons.Icon.DOCUMENT,AppleStyle.ICON_TILE_BG,AppleStyle.ICON_TILE_INK);
        hero.addView(heroTitle,space(0,6));
        TextView heroDesc=label("녹음·영상에서 음성을 추출해 200MB 이하로 보내요.",13,AppleStyle.SECONDARY,false);
        hero.addView(heroDesc,space(0,14));
        library=AppleStyle.button(this,"보관함에서 파일 선택",true);
        library.setOnClickListener(v->{
            Intent intent=new Intent(this,RecordingLibraryActivity.class).putExtra("notebook_select",true);
            startActivityForResult(intent,PICK_LIBRARY);
            LogosMotion.forward(this);
        });
        hero.addView(library,AppleStyle.fullWidth(this,0,0));
        page.addView(hero,space(0,12));

        LinearLayout group=AppleStyle.card(this);
        choose=notebookRow(group,"휴대폰에서 음성·영상 선택",LogosIcons.Icon.HEADPHONES,()->pick());
        AppleStyle.addDivider(group,64);
        notebookRow(group,"NotebookLM 열기",LogosIcons.Icon.DOCUMENT,()->openNotebook());
        AppleStyle.addDivider(group,64);
        notebookRow(group,"내 노트북 주소 연결",LogosIcons.Icon.EDIT,()->configureNotebook());
        page.addView(group,space(0,12));

        LinearLayout noteBox=new LinearLayout(this);
        noteBox.setOrientation(LinearLayout.VERTICAL);
        noteBox.setPadding(dp(14),dp(12),dp(14),dp(12));
        noteBox.setBackground(AppleStyle.subCardBackground(this,AppleStyle.SUB_CARD));
        targetLabel=label("",12,AppleStyle.SECONDARY,false);
        noteBox.addView(targetLabel,space(0,0));
        page.addView(noteBox,space(0,8));
        updateTarget();refreshActions();
    }
    private View notebookRow(LinearLayout group,String title,LogosIcons.Icon icon,Runnable action){
        LinearLayout row=new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(android.view.Gravity.CENTER_VERTICAL);
        row.setPadding(dp(16),0,dp(16),0);
        row.setClickable(true);
        row.setFocusable(true);
        row.setContentDescription(title);
        AppleStyle.quietAction(row,false);
        TextView label=AppleStyle.label(this,title,14,AppleStyle.INK,true);
        label.setSingleLine(true);
        label.setEllipsize(android.text.TextUtils.TruncateAt.END);
        LogosIcons.pastelStart(label,icon,AppleStyle.ICON_TILE_BG,AppleStyle.ICON_TILE_INK);
        row.addView(label,new LinearLayout.LayoutParams(0,-2,1));
        android.widget.ImageView chevron=LogosIcons.image(this,LogosIcons.Icon.CHEVRON,AppleStyle.TERTIARY);
        row.addView(chevron,new LinearLayout.LayoutParams(dp(22),dp(22)));
        row.setOnClickListener(v->{if(v.isEnabled())action.run();});
        group.addView(row,new LinearLayout.LayoutParams(-1,dp(54)));
        return row;
    }
    private void updateTarget(){
        if(targetLabel==null)return;
        String saved=AppSettings.get(this,NOTEBOOK_URL,"");
        targetLabel.setText((NotebookPolicy.notebookUrl(saved).isEmpty()?"주소를 연결하지 않으면 NotebookLM 첫 화면이 열려요.":"이 기기에서 연결한 내 노트북이 열려요.")+" 파일은 200MB까지 보낼 수 있어요. 영상에 소리가 있어야 해요.");
    }
    private void configureNotebook(){
        EditText input=new EditText(this);input.setSingleLine(true);input.setTextSize(15);
        input.setTypeface(AppleStyle.font(this,false));
        input.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_URI);
        input.setHint("https://notebook.google.com/notebook/…");input.setText(AppSettings.get(this,NOTEBOOK_URL,""));
        int pad=dp(18);input.setPadding(pad,dp(8),pad,dp(8));
        AlertDialog dialog=AppleStyle.dialogBuilder(this,"내 노트북 주소 연결")
            .setMessage("NotebookLM에서 노트북 주소를 복사해 붙여 넣으세요. 주소는 이 기기에만 저장돼요.")
            .setView(input).setNegativeButton("취소",null)
            .setNeutralButton("연결 해제",(d,w)->{AppSettings.prefs(this).edit().remove(NOTEBOOK_URL).apply();updateTarget();})
            .setPositiveButton("저장",null).create();
        dialog.setOnShowListener(v->dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(b->{
            String value=NotebookPolicy.notebookUrl(input.getText().toString());
            if(value.isEmpty()){input.setError("NotebookLM 노트북 주소를 확인해 주세요");return;}
            AppSettings.prefs(this).edit().putString(NOTEBOOK_URL,value).apply();updateTarget();dialog.dismiss();
        }));dialog.show();
    }
    private void openNotebook(){
        String value=NotebookPolicy.notebookUrl(AppSettings.get(this,NOTEBOOK_URL,""));
        if(value.isEmpty())value="https://notebook.google.com/";
        try{startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(value)));}
        catch(Exception error){Toast.makeText(this,"NotebookLM을 열 앱을 찾지 못했어요",Toast.LENGTH_LONG).show();}
    }
    private void pick(){
        Intent picker=new Intent(Intent.ACTION_OPEN_DOCUMENT);picker.addCategory(Intent.CATEGORY_OPENABLE);
        picker.setType("*/*");picker.putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"audio/*","video/*"});
        picker.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try{startActivityForResult(picker,PICK_MEDIA);}
        catch(Exception error){Toast.makeText(this,"파일 선택 화면을 열지 못했어요",Toast.LENGTH_LONG).show();}
    }
    private boolean busy(){return job!=null&&!job.done;}
    private void prepareFromIntent(Intent intent,boolean autoSend){
        prepare(intent.getData(),intent.getStringExtra("notebook_media_mime"),
            intent.getStringExtra("notebook_media_name"),autoSend);
    }
    private void prepare(Uri uri,String mime,String name,boolean autoSend){
        if(uri==null)return;
        NotebookWorkService.Job requested=NotebookWorkService.request(this,uri,mime==null?"":mime,
            name==null?"":name,null,null);
        if(requested==null){showStartError();return;}
        useJob(requested);
        sendWhenReady=autoSend;
        syncWork();
    }
    private void useJob(NotebookWorkService.Job work){
        job=work;
        source=work.source;sourceName=work.name.isEmpty()?DEFAULT_FILE_NAME:work.name;sourceMime=work.mime;
        adoptReady(work.ready);
        status.setText(work.message);
        refreshActions();
    }
    private void syncWork(){
        ui.removeCallbacks(jobTick);
        NotebookWorkService.Job latest=NotebookWorkService.latest();
        if(latest==null)return;
        if(job!=latest){sendWhenReady=false;useJob(latest);}
        if(!job.done){
            if(!status.getText().toString().equals(job.message))status.setText(job.message);
            if(resumed)ui.postDelayed(jobTick,250);
        }else if(rendered!=job){
            rendered=job;
            adoptReady(job.ready);
            status.setText(job.message);
            refreshActions();
            PowerManager power=(PowerManager)getSystemService(POWER_SERVICE);
            boolean send=ready!=null&&sendWhenReady&&resumed&&(power==null||power.isInteractive());
            sendWhenReady=false;
            if(send)sendReady();
        }
    }
    private void adoptReady(NotebookMedia.Prepared audio){
        ready=audio==null?null:audio.uri;
        readyName=audio==null?"":audio.name;
        readyMime=audio==null?"":audio.mime;
        readyBytes=audio==null?-1:audio.bytes;
    }
    private void restoreNotice(Intent notice){
        if(notice==null||!notice.hasExtra("notebook_work_message"))return;
        status.setText(notice.getStringExtra("notebook_work_message"));
        String uri=notice.getStringExtra("notebook_ready_uri");
        if(uri!=null)adoptReady(new NotebookMedia.Prepared(Uri.parse(uri),notice.getStringExtra("notebook_ready_name"),
            notice.getStringExtra("notebook_ready_mime"),notice.getLongExtra("notebook_ready_bytes",-1)));
        refreshActions();
    }
    private void showStartError(){
        syncWork();
        if(!busy())status.setText("작업을 시작하지 못했어요. 파일을 다시 선택해 주세요.");
    }
    private void refreshActions(){
        if(resend==null)return;
        boolean busy=busy();
        choose.setEnabled(!busy);library.setEnabled(!busy);
        cancel.setVisibility(busy?View.VISIBLE:View.GONE);
        cancel.setEnabled(busy&&!job.cancelled);
        boolean prepared=ready!=null&&!busy;
        AppleStyle.accent(library,!prepared&&!busy);
        resend.setVisibility(prepared?View.VISIBLE:View.GONE);
        saveCopy.setVisibility(prepared?View.VISIBLE:View.GONE);
        edit.setVisibility((ready!=null||source!=null)&&!busy?View.VISIBLE:View.GONE);
        refreshFileCard();
    }
    private void refreshFileCard(){
        boolean hasFile=source!=null||ready!=null;
        fileCard.setVisibility(hasFile||status.length()>0?View.VISIBLE:View.GONE);
        fileLabel.setVisibility(hasFile?View.VISIBLE:View.GONE);
        if(hasFile){
            String name=ready!=null&&(source==null||DEFAULT_FILE_NAME.equals(sourceName))?readyName:sourceName;
            fileLabel.setText(RecordingNamePolicy.displayTitle(name==null||name.isEmpty()?DEFAULT_FILE_NAME:name));
        }
    }
    private void sendReady(){
        if(ready==null||busy())return;
        NotebookWorkService.clearNotice(this);
        if(NotebookPolicy.tooLarge(readyBytes)){
            status.setText("200MB보다 큰 파일은 보낼 수 없어요. 필요한 구간만 잘라 다시 보내 주세요.");
            AppleStyle.dialogBuilder(this,"음성 파일이 너무 커요")
                .setMessage("필요한 구간만 잘라 200MB 이하로 저장해 주세요.")
                .setNegativeButton("닫기",null).setPositiveButton("음성 구간 편집",(d,w)->openEditor()).show();return;
        }
        if(NotebookShare.tryShareAudio(this,ready,readyMime,readyName)){
            status.setText("NotebookLM에서 노트북을 골라 파일을 추가해 주세요. 슬라이드는 스튜디오에서 만들 수 있어요.");
        }else{
            status.setText("NotebookLM에 바로 보내지 못했어요. 파일을 저장한 뒤 NotebookLM에서 추가해 주세요.");
            AppleStyle.dialogBuilder(this,"음성 파일을 저장할까요?")
                .setMessage("NotebookLM에서 ‘소스 추가’를 누르고 ‘오디오 파일’을 선택해 주세요.")
                .setNegativeButton("저장 없이 취소",null).setPositiveButton("음성 파일 저장",(d,w)->chooseSaveLocation()).show();
        }
    }
    private void chooseSaveLocation(){
        if(ready==null||busy())return;
        Intent intent=new Intent(Intent.ACTION_CREATE_DOCUMENT);intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType(readyMime.equals("audio/*")?"application/octet-stream":readyMime);
        intent.putExtra(Intent.EXTRA_TITLE,readyName.isEmpty()?"NotebookLM_음성.m4a":readyName);
        try{startActivityForResult(intent,SAVE_AUDIO);}
        catch(Exception error){Toast.makeText(this,"파일 저장 화면을 열지 못했어요",Toast.LENGTH_LONG).show();}
    }
    private void saveTo(Uri destination){
        if(destination==null||ready==null||busy())return;
        NotebookWorkService.Job requested=NotebookWorkService.request(this,source,sourceMime,sourceName,
            new NotebookMedia.Prepared(ready,readyName,readyMime,readyBytes),destination);
        if(requested==null){showStartError();return;}
        useJob(requested);
        sendWhenReady=false;
        syncWork();
    }
    private void cancelWork(){
        sendWhenReady=false;
        NotebookWorkService.cancel(job);
        refreshActions();
        syncWork();
    }
    private void openEditor(){
        Uri uri=ready!=null?ready:source;if(uri==null)return;
        Intent intent=new Intent(this,AudioEditorActivity.class);intent.putExtra(AudioEditorActivity.EXTRA_URI,uri.toString());
        intent.putExtra(AudioEditorActivity.EXTRA_NAME,ready!=null?readyName:sourceName);intent.setData(uri);
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);LogosMotion.start(this,intent);
    }
    @Override protected void onActivityResult(int request,int result,Intent data){
        super.onActivityResult(request,result,data);
        if(result!=RESULT_OK||data==null||data.getData()==null)return;
        if(request==PICK_MEDIA){
            Uri uri=data.getData();
            if((data.getFlags()&Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)!=0)
                try{getContentResolver().takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);}
                catch(SecurityException ignored){}
            prepare(uri,"","",false);
        }
        else if(request==PICK_LIBRARY)prepareFromIntent(data,false);
        else if(request==SAVE_AUDIO)saveTo(data.getData());
    }
    @Override protected void onSaveInstanceState(Bundle out){
        super.onSaveInstanceState(out);
        if(source!=null)out.putString("source",source.toString());if(ready!=null)out.putString("ready",ready.toString());
        out.putString("source_name",sourceName);out.putString("source_mime",sourceMime);out.putString("ready_name",readyName);
        out.putString("ready_mime",readyMime);out.putLong("ready_bytes",readyBytes);
        if(status!=null)out.putString("status",status.getText().toString());
    }
    @Override protected void onNewIntent(Intent intent){
        super.onNewIntent(intent);setIntent(intent);sendWhenReady=false;
        if(intent.getData()!=null)prepareFromIntent(intent,true);
        else if(NotebookWorkService.latest()==null)restoreNotice(intent);
        else syncWork();
    }
    @Override protected void onResume(){
        super.onResume();
        if(AppleStyle.refreshIfChanged(this,renderedDark))return;
        resumed=true;
        miniPlayback.onResume();
        syncWork();
    }
    @Override protected void onPause(){
        miniPlayback.onPause();
        resumed=false;sendWhenReady=false;ui.removeCallbacks(jobTick);super.onPause();
    }

    @Override protected void onStop(){
        miniPlayback.onStop();
        super.onStop();
    }
    @Override public void onBackPressed(){LogosNavigation.backOrHome(this);}
}
