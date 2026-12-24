package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.MediaStore;
import android.text.InputType;
import android.view.Gravity;
import android.widget.EditText;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import java.io.File;
import java.io.IOException;
import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Locale;
import java.util.TimeZone;
import org.json.JSONArray;
import org.json.JSONObject;

/** File naming is a dedicated user-requested step, not a global blocking dialog. */
public final class RecordingNameActivity extends Activity {
    private boolean renderedDark;
    public static final String EXTRA_DIRECT_URI="rename_uri";
    public static final String EXTRA_DIRECT_NAME="rename_name";
    public static final String EXTRA_DIRECT_MIME="rename_mime";
    static final String EXTRA_SHOW_RESULT="show_saved_result";
    private JSONObject item;
    private boolean fromQueue,editingName;
    private EditText input;
    private String mime;
    @Override public void onBackPressed(){
        if(showsResult()&&editingName){
            editingName=false;
            draw();
            return;
        }
        LogosNavigation.backOrHome(this);
    }
    private boolean showsResult(){
        return fromQueue||getIntent().getBooleanExtra(EXTRA_SHOW_RESULT,false);
    }
    @Override protected void onResume(){
        super.onResume();
        AppleStyle.refreshIfChanged(this,renderedDark);
    }
    @Override public void onCreate(Bundle state){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(state);
        AppSettings.base(this);
        AppleStyle.window(this);
        String uri=getIntent().getStringExtra(EXTRA_DIRECT_URI);
        if(uri!=null&&!uri.isEmpty()){
            try{
                item=new JSONObject();
                item.put("uri",uri);
                item.put("name",getIntent().getStringExtra(EXTRA_DIRECT_NAME));
                mime=getIntent().getStringExtra(EXTRA_DIRECT_MIME);
            }catch(Exception ex){finish();return;}
            fromQueue=false;
        }else{
            item=RecordingNames.peek(this);
            fromQueue=true;
            mime=item==null?"video/mp4":item.optString("mime","video/mp4");
        }
        if(item==null){LogosNavigation.go(this,"library");finish();return;}
        editingName=state!=null&&state.getBoolean("editing_name");
        draw();
        if(input!=null&&state!=null&&state.containsKey("theme_name_input")){
            input.setText(state.getString("theme_name_input",""));
            input.setSelection(input.length());
        }
    }
    @Override protected void onSaveInstanceState(Bundle out){
        out.putBoolean("editing_name",editingName);
        if(input!=null)out.putString("theme_name_input",input.getText().toString());
        super.onSaveInstanceState(out);
    }
    private int dp(int n){return AppleStyle.dp(this,n);}
    private void draw(){
        final String uri=item.optString("uri","");
        final String filename=item.optString("name","녹화 파일.mp4");
        final String extension=RecordingNames.extension(filename);
        final String base=filename.substring(0,Math.max(0,filename.length()-extension.length()));
        if(showsResult()&&!editingName){
            input=null;
            drawSaved(uri,filename,base,extension);
            return;
        }

        LinearLayout shell=new LinearLayout(this);
        shell.setOrientation(LinearLayout.VERTICAL);
        shell.setBackgroundColor(AppleStyle.CANVAS);
        shell.addView(AppleStyle.screenHeader(this,"파일 이름 변경",null,this::onBackPressed));
        android.widget.ScrollView scrolling=new android.widget.ScrollView(this);
        scrolling.setFillViewport(true);
        scrolling.setBackgroundColor(AppleStyle.CANVAS);
        LinearLayout screen=new LinearLayout(this);
        screen.setOrientation(LinearLayout.VERTICAL);
        screen.setBackgroundColor(AppleStyle.CANVAS);
        screen.setPadding(dp(16),dp(14),dp(16),dp(24));
        scrolling.addView(screen,new android.widget.ScrollView.LayoutParams(-1,-2));
        shell.addView(scrolling,new LinearLayout.LayoutParams(-1,0,1));
        setContentView(shell);
        TextView help=AppleStyle.label(this,
            "파일 형식과 원본 내용은 그대로 유지돼요.",
            14,AppleStyle.SECONDARY,false);
        LinearLayout.LayoutParams hp=new LinearLayout.LayoutParams(-1,-2);
        hp.topMargin=dp(0);hp.bottomMargin=dp(20);
        screen.addView(help,hp);

        TextView label=AppleStyle.label(this,"파일 이름",14,AppleStyle.INK,true);
        screen.addView(label);
        input=new EditText(this);
        input.setSingleLine(true);
        input.setText(base);
        input.setSelection(input.length());
        input.setHint("파일 이름 입력");
        input.setTextSize(16);
        input.setTypeface(AppleStyle.font(this,false));
        input.setTextColor(AppleStyle.INK);
        input.setPadding(dp(14),0,dp(14),0);
        input.setBackground(AppleStyle.bordered(this,AppleStyle.SURFACE,AppleStyle.INPUT));
        LinearLayout.LayoutParams field=new LinearLayout.LayoutParams(-1,dp(55));
        field.topMargin=dp(9);
        screen.addView(input,field);
        TextView suffix=AppleStyle.label(this,
            "파일 형식 "+extension+"  ·  이름을 바꿔도 형식은 그대로 유지돼요",12,AppleStyle.SECONDARY,false);
        LinearLayout.LayoutParams ext=new LinearLayout.LayoutParams(-1,-2);
        ext.topMargin=dp(9);ext.bottomMargin=dp(25);
        screen.addView(suffix,ext);

        Button save=AppleStyle.button(this,"이름 저장",true);
        save.setOnClickListener(v->{
            try{
                String renamed=RecordingNames.rename(this,item,input.getText().toString());
                Toast.makeText(this,"이름 변경 완료",Toast.LENGTH_SHORT).show();
                if(showsResult()){
                    item.put("name",renamed);
                    editingName=false;
                    draw();
                }else showResult(renamed,item.optString("uri",uri));
            }catch(Exception error){
                input.setError(error.getMessage()==null?
                    "이름을 확인해 주세요":error.getMessage());
            }
        });
        screen.addView(save,new LinearLayout.LayoutParams(-1,dp(49)));
        Button play=AppleStyle.button(this,fromQueue?"이름 그대로 사용하고 재생":"파일 재생",false);
        LinearLayout.LayoutParams playP=new LinearLayout.LayoutParams(-1,dp(48));
        playP.topMargin=dp(10);
        screen.addView(play,playP);
        play.setOnClickListener(v->{
            String currentUri=item.optString("uri",uri);
            if(fromQueue)RecordingNames.complete(this,uri);
            play(currentUri,filename);
        });
        Button library=AppleStyle.button(this,"보관함으로",false);
        LinearLayout.LayoutParams libP=new LinearLayout.LayoutParams(-1,dp(46));
        libP.topMargin=dp(11);
        screen.addView(library,libP);
        library.setOnClickListener(v->{
            LogosNavigation.go(this,"library");
            finish();
        });
        TextView note=AppleStyle.label(this,
            "녹화 파일 이름을 나중에 변경하려면 보관함의 파일 옵션을 이용하세요.",
            12,AppleStyle.TERTIARY,false);
        LinearLayout.LayoutParams n=new LinearLayout.LayoutParams(-1,-2);
        n.topMargin=dp(17);
        screen.addView(note,n);
    }
    private void drawSaved(String uri,String filename,String base,String extension){
        LinearLayout screen=new LinearLayout(this);
        screen.setOrientation(LinearLayout.VERTICAL);
        screen.setBackgroundColor(AppleStyle.CANVAS);
        setContentView(screen);
        screen.addView(AppleStyle.screenHeader(this,"저장 완료"));
        android.widget.ScrollView scroll=new android.widget.ScrollView(this);
        LinearLayout body=new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setPadding(dp(16),dp(16),dp(16),dp(16));
        scroll.addView(body);
        screen.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        TextView status=AppleStyle.centerLabel(this,"보관함에 저장됨",14,AppleStyle.GREEN,true);
        body.addView(status,new LinearLayout.LayoutParams(-1,-2));
        String format=extension.replace(".","").toUpperCase(Locale.ROOT);
        java.util.regex.Matcher automatic=RecordingNamePolicy.AUTO_FILE.matcher(filename);
        boolean generated=automatic.matches();
        String heading=generated?automatic.group(1):base;
        TextView title=AppleStyle.label(this,heading,27,AppleStyle.INK,true);
        title.setPadding(0,dp(6),0,dp(5));
        body.addView(title);
        String recorded=generated?automatic.group(3)+"."+automatic.group(4)+"."+automatic.group(5)+" "+
            automatic.group(6)+":"+automatic.group(7):"";
        TextView details=AppleStyle.label(this,format,13,AppleStyle.SECONDARY,false);
        body.addView(details);
        if(!recorded.isEmpty())body.addView(AppleStyle.label(this,recorded+" 녹화·녹음 시작",13,AppleStyle.SECONDARY,false));
        new Thread(()->{
            long duration=0;
            android.media.MediaMetadataRetriever metadata=new android.media.MediaMetadataRetriever();
            try{
                metadata.setDataSource(this,Uri.parse(uri));
                duration=Long.parseLong(metadata.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION))/1000;
            }catch(Exception ignored){
                // The file may be on an unavailable volume.
            }finally{
                try{metadata.release();}catch(Exception ignored){}
            }
            if(duration<=0)return;
            String time=String.format(Locale.US,"%d:%02d",duration/60,duration%60);
            runOnUiThread(()->{if(!isFinishing()&&details.isAttachedToWindow())details.setText(time+" · "+format);});
        },"LogosboxSavedMetadata").start();

        LinearLayout fileCard=new LinearLayout(this);
        fileCard.setOrientation(LinearLayout.VERTICAL);
        fileCard.setPadding(dp(14),dp(11),dp(14),dp(9));
        fileCard.setBackground(AppleStyle.cardBackground(this));
        AppleStyle.styleCardElevation(fileCard);
        fileCard.addView(AppleStyle.label(this,"파일 이름",13,AppleStyle.INK,true));
        fileCard.addView(AppleStyle.label(this,filename,14,AppleStyle.SECONDARY,false));
        Button rename=AppleStyle.button(this,"이름 변경",false);
        AppleStyle.quietAction(rename,false);
        rename.setTextColor(AppleStyle.ACCENT);
        rename.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
        rename.setPadding(0,0,dp(11),0);
        rename.setOnClickListener(v->{editingName=true;draw();});
        fileCard.addView(rename,new LinearLayout.LayoutParams(-2,dp(48)));
        LinearLayout.LayoutParams fileSpace=new LinearLayout.LayoutParams(-1,-2);
        fileSpace.topMargin=dp(19);
        body.addView(fileCard,fileSpace);

        LinearLayout actions=new LinearLayout(this);
        actions.setPadding(dp(16),dp(10),dp(16),dp(16));
        Button playButton=AppleStyle.button(this,"재생",true);
        LogosIcons.start(playButton,LogosIcons.Icon.PLAY);
        playButton.setOnClickListener(v->{if(fromQueue)RecordingNames.complete(this,uri);play(uri,filename);});
        actions.addView(playButton,new LinearLayout.LayoutParams(0,-2,1));
        Button library=AppleStyle.button(this,"보관함에서 보기",false);
        library.setOnClickListener(v->{
            if(fromQueue)RecordingNames.complete(this,uri);
            LogosNavigation.go(this,"library");finish();
        });
        LinearLayout.LayoutParams right=new LinearLayout.LayoutParams(0,-2,1);
        right.setMarginStart(dp(8));
        actions.addView(library,right);
        screen.addView(actions);
    }

    private void showResult(String name,String uri){
        AppleStyle.dialogBuilder(this,"파일 이름 저장 완료")
            .setMessage(name)
            .setPositiveButton("재생",(d,w)->play(uri,name))
            .setNegativeButton("보관함",(d,w)->{
                LogosNavigation.go(this,"library");
                finish();
            }).show();
    }
    private void play(String uri,String name){
        Intent i=new Intent(this,RecordedMediaActivity.class);
        i.putExtra(RecordedMediaActivity.EXTRA_MEDIA_URI,uri);
        i.putExtra(RecordedMediaActivity.EXTRA_MIME,mime);
        i.putExtra(RecordedMediaActivity.EXTRA_FILENAME,name);
        i.setData(Uri.parse(uri));
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        LogosMotion.start(this,i);
        finish();
    }
}
 
/** Persist prompts across background, lock screen and scheduled recordings. */
final class RecordingNames {
    static final String ACTION_READY="com.church.recordmod.RECORDING_NAME_READY";
    private static final String PREFS="logosbox_recording_naming_v1";
    private static final String KEY="pending";
    private static final TimeZone SEOUL=TimeZone.getTimeZone("Asia/Seoul");
    private RecordingNames(){}

    static String generatedName(boolean audio,String extension,long recordedAt){
        return generatedName(audio,extension,recordedAt,recordedAt);
    }
    static String generatedName(boolean audio,String extension,long startedAt,long endedAt){
        return generatedName(audio,extension,startedAt,endedAt,null);
    }
    static String generatedName(boolean audio,String extension,long startedAt,long endedAt,String playbackTitle){
        return RecordingNamePolicy.generate(audio,extension,startedAt,endedAt,playbackTitle);
    }
    static String extension(String filename){
        if(filename==null)return ".mp4";
        int i=filename.lastIndexOf('.');
        return i>=0?filename.substring(i):".mp4";
    }
    private static SharedPreferences pref(Context c){
        return c.getApplicationContext().getSharedPreferences(PREFS,Context.MODE_PRIVATE);
    }
    private static JSONArray load(Context c){
        try{return new JSONArray(pref(c).getString(KEY,"[]"));}
        catch(Exception ignored){return new JSONArray();}
    }
    static synchronized boolean hasPending(Context c){return load(c).length()>0;}
    static synchronized JSONObject peek(Context c){
        JSONArray a=load(c);
        return a.length()==0?null:a.optJSONObject(0);
    }
    private static String actualName(Context c,Uri uri,String fallback){
        if(!"content".equals(uri.getScheme()))return fallback;
        try(Cursor q=c.getContentResolver().query(uri,
            new String[]{MediaStore.MediaColumns.DISPLAY_NAME},null,null,null)){
            if(q!=null&&q.moveToFirst()&&q.getString(0)!=null)return q.getString(0);
        }catch(Exception ignored){}
        return fallback;
    }
    static synchronized void enqueue(Context c,Uri uri,String name,String mime){
        if(uri==null||name==null)return;
        JSONArray a=load(c);
        String key=uri.toString();
        for(int i=0;i<a.length();i++){
            JSONObject old=a.optJSONObject(i);
            if(old!=null&&key.equals(old.optString("uri")))return;
        }
        try {
            JSONObject p=new JSONObject();
            p.put("uri",key);
            p.put("name",actualName(c,uri,name));
            p.put("mime",mime==null?"video/mp4":mime);
            p.put("at",System.currentTimeMillis());
            a.put(p);
            if(!pref(c).edit().putString(KEY,a.toString()).commit())
                AppLog.e("Logosbox","Pending filename prompt was not persisted");
        }catch(Exception e){AppLog.e("Logosbox","Cannot queue recording name",e);}
    }
    static synchronized void complete(Context c,String uri){
        JSONArray before=load(c),after=new JSONArray();
        for(int i=0;i<before.length();i++){
            JSONObject p=before.optJSONObject(i);
            if(p!=null&&!uri.equals(p.optString("uri")))after.put(p);
        }
        pref(c).edit().putString(KEY,after.toString()).commit();
    }
    private static String safeBase(String raw){
        if(raw==null)return "";
        StringBuilder out=new StringBuilder();
        for(int i=0;i<raw.length();i++){
            char ch=raw.charAt(i);
            if(ch=='/'||ch=='\\'||ch==':'||ch=='*'||ch=='?'||
               ch=='"'||ch=='<'||ch=='>'||ch=='|'||
               Character.isISOControl(ch))out.append(' ');
            else out.append(ch);
        }
        String val=out.toString().trim();
        while(val.endsWith("."))val=val.substring(0,val.length()-1).trim();
        return val.length()>110?val.substring(0,110).trim():val;
    }
    static synchronized String rename(Context c,JSONObject pending,String typed)throws IOException{
        String old=pending.optString("name","");
        String ext=extension(old);
        String base=typed==null?"":typed.trim();
        if(base.toLowerCase(Locale.ROOT).endsWith(ext.toLowerCase(Locale.ROOT)))
            base=base.substring(0,base.length()-ext.length());
        base=safeBase(base);
        if(base.length()==0)throw new IOException("이름을 입력해 주세요");
        String target=base+ext;
        String key=pending.optString("uri","");
        if(key.length()==0)throw new IOException("저장된 파일 주소가 없어요");
        Uri uri=Uri.parse(key);
        Long preserve=RecordingNamePolicy.recordedInstantFromAutoName(old);
        if(preserve==null)preserve=mediaStoreAddedMillis(c,uri);
        if(!old.equals(target)){
            if("content".equals(uri.getScheme())&&SavedPlaybackProvider.authority().equals(uri.getAuthority())&&
                uri.getPathSegments().size()>=2&&"download".equals(uri.getPathSegments().get(0))){
                target=OfflineStore.renameDisplayTitle(c,uri,target);
            }else if("content".equals(uri.getScheme())){
                ContentValues change=new ContentValues();
                change.put(MediaStore.MediaColumns.DISPLAY_NAME,target);
                try {
                    if(c.getContentResolver().update(uri,change,null,null)<1)
                        throw new IOException("파일명 변경 권한을 확인해 주세요");
                }catch(SecurityException ex){throw new IOException("파일 이름을 바꿀 권한이 없어요",ex);}
            }else if("file".equals(uri.getScheme())){
                File previous=new File(uri.getPath());
                File destination=new File(previous.getParentFile(),target);
                if(!previous.exists()||destination.exists()||!previous.renameTo(destination))
                    throw new IOException("기존 파일을 찾거나 이름을 변경할 수 없어요");
                String updatedUri=Uri.fromFile(destination).toString();
                try{pending.put("uri",updatedUri);}catch(Exception ignored){}
                if(preserve!=null&&preserve>0)RecordingLibraryDates.remember(c,updatedUri,preserve);
                complete(c,key);
                return target;
            }else throw new IOException("지원하지 않는 저장 경로예요");
        }
        if(preserve!=null&&preserve>0)RecordingLibraryDates.remember(c,key,preserve);
        complete(c,key);
        return target;
    }

    private static long mediaStoreAddedMillis(Context c,Uri uri){
        if(uri==null||!"content".equals(uri.getScheme()))return 0L;
        try(Cursor q=c.getContentResolver().query(uri,
                new String[]{MediaStore.MediaColumns.DATE_ADDED},null,null,null)){
            if(q!=null&&q.moveToFirst())return Math.max(0L,q.getLong(0))*1000L;
        }catch(Exception ignored){}
        return 0L;
    }
}
