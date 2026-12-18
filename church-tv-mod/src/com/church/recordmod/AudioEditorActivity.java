package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Color;
import android.media.AudioAttributes;
import android.media.MediaPlayer;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.io.File;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

/** Precise waveform selection and non-destructive audio trimming UI. */
public final class AudioEditorActivity extends Activity {
    private boolean renderedDark;
    public static final String EXTRA_URI="audio_editor_uri";
    public static final String EXTRA_NAME="audio_editor_name";
    private static final int PICK_AUDIO=9214;
    private final ExecutorService jobs=Executors.newSingleThreadExecutor();
    private final ExecutorService waveformJobs=Executors.newSingleThreadExecutor();
    private final ExecutorService previewJobs=Executors.newSingleThreadExecutor();
    private final SelectionHistory history=new SelectionHistory(100);
    private final Handler handler=new Handler(Looper.getMainLooper());
    private Future<?> analysis;
    private Uri source;
    private String sourceName="음성 파일";
    private AudioClipEngine.Saved lastSaved;
    private long savedStartMs=-1,savedEndMs=-1;
    private AudioWaveformView waveform;
    private TextView status,filename,selection,waveformStatus;
    private LinearLayout editing,footer;
    private View footerDivider;
    private Button startButton,endButton,previewButton,shareButton,exportButton,chooseFile,resultButton;
    private android.widget.ImageButton undoButton,redoButton;
    private CheckBox preciseCut;
    private MediaPlayer preview;
    private boolean previewPrepared;
    private Future<?> previewTask;
    private File previewFile;
    private long previewStartMs,previewEndMs,previewRevision;
    private AudioClipEngine.Info sourceInfo;
    private Mp3Tags sourceTags;
    private long durationMs=1;
    private long sourceRevision=0;
    private long restoreSelectionStart=-1,restoreSelectionEnd=-1;
    private boolean metadataReady=false;
    private boolean busy;
    private final MiniPlaybackShell miniPlayback=new MiniPlaybackShell(this);
    private final Runnable previewTick=new Runnable(){
        @Override public void run(){
            if(preview==null)return;
            try{
                if(preview.isPlaying()&&preview.getCurrentPosition()>=waveform.endMs()){
                    stopPreview();return;
                }
                if(preview.isPlaying())waveform.setPlayhead(preview.getCurrentPosition());
                handler.postDelayed(this,75);
            }catch(Exception ignored){stopPreview();}
        }
    };
    private int dp(int n){return AppleStyle.dp(this,n);}
    private LinearLayout vertical(){
        LinearLayout v=new LinearLayout(this);v.setOrientation(LinearLayout.VERTICAL);return v;
    }
    private LinearLayout horizontal(){
        LinearLayout v=new LinearLayout(this);v.setOrientation(LinearLayout.HORIZONTAL);
        v.setGravity(Gravity.CENTER_VERTICAL);return v;
    }
    private LinearLayout.LayoutParams space(int before,int after){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(before);p.bottomMargin=dp(after);return p;
    }
    private TextView label(String t,int sp){
        return AppleStyle.label(this,t,sp,AppleStyle.INK,false);
    }
    private Button button(String t,boolean primary){return AppleStyle.button(this,t,primary);}
    private void rowButton(LinearLayout row,Button b){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(0,dp(49),1);
        p.leftMargin=dp(3);p.rightMargin=dp(3);
        row.addView(b,p);
    }

    @Override public void onCreate(Bundle state){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(state);
        AppSettings.base(this);AppleStyle.window(this);
        build();
        Intent i=getIntent();
        if(state!=null){
            restoreSelectionStart=state.getLong("theme_editor_start",-1);
            restoreSelectionEnd=state.getLong("theme_editor_end",-1);
            preciseCut.setChecked(state.getBoolean("theme_editor_precise",false));
        }
        String given=state==null?i.getStringExtra(EXTRA_URI):
            state.getString("theme_editor_uri",i.getStringExtra(EXTRA_URI));
        Uri initial=given==null?i.getData():Uri.parse(given);
        if(initial!=null)openAudio(initial,state==null?i.getStringExtra(EXTRA_NAME):
            state.getString("theme_editor_name",i.getStringExtra(EXTRA_NAME)));
        else{
            exportButton.setEnabled(false);
            shareButton.setEnabled(false);
            status.setText("편집할 음성이나 음악을 선택해 주세요. 원본 파일은 그대로 유지돼요.");
        }
    }
    private void build(){
        LinearLayout screen=vertical();
        screen.setBackgroundColor(AppleStyle.CANVAS);
        setContentView(screen);
        screen.addView(AppleStyle.screenHeader(this,"음악 파형 편집"),space(0,0));
        ScrollView scroll=new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setVerticalScrollBarEnabled(false);
        LinearLayout root=vertical();
        root.setPadding(dp(16),dp(12),dp(16),dp(18));
        scroll.addView(root,new ScrollView.LayoutParams(-1,-2));
        screen.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        miniPlayback.dock(screen);

        LinearLayout pickerCard=AppleStyle.card(this);
        pickerCard.setPadding(dp(16),dp(18),dp(16),dp(18));
        filename=AppleStyle.centerLabel(this,"음성이나 음악 파일을 선택해 주세요",17,AppleStyle.INK,true);
        filename.setPadding(dp(8),dp(2),dp(8),dp(4));
        filename.setMaxLines(2);
        filename.setEllipsize(android.text.TextUtils.TruncateAt.END);
        pickerCard.addView(filename,space(0,10));
        chooseFile=button("음성 파일 선택",true);
        chooseFile.setOnClickListener(v->pick());
        pickerCard.addView(chooseFile,AppleStyle.fullWidth(this,0,0));
        root.addView(pickerCard,space(0,12));
        editing=vertical();
        root.addView(editing,new LinearLayout.LayoutParams(-1,-2));
        editing.setVisibility(View.GONE);
        waveformStatus=label("파일을 열면 소리의 파형이 보여요.",12);
        waveformStatus.setTextColor(AppleStyle.SECONDARY);
        waveformStatus.setPadding(dp(4),0,dp(4),dp(7));
        editing.addView(waveformStatus);
        waveform=new AudioWaveformView(this);
        waveform.setBackground(AppleStyle.cardBackground(this));
        waveform.setClipToOutline(true);
        waveform.setWaveform(new float[0],1000);
        waveform.setEnabled(false);
        editing.addView(waveform,new LinearLayout.LayoutParams(-1,dp(218)));
        waveform.setOnSelectionChanged((start,end)->updateSelection());
        waveform.setOnSelectionCommit((start,end)->recordSelection());
        history.reset(0,1000);

        LinearLayout zoom=horizontal();
        rowButton(zoom,button("− 축소",false));
        ((Button)zoom.getChildAt(0)).setOnClickListener(v->waveform.zoom(1.7f));
        rowButton(zoom,button("+ 확대",false));
        ((Button)zoom.getChildAt(1)).setOnClickListener(v->waveform.zoom(.6f));
        rowButton(zoom,button("전체",false));
        ((Button)zoom.getChildAt(2)).setOnClickListener(v->waveform.showAll());
        Button zoomSelection=button("구간 확대",false);
        rowButton(zoom,zoomSelection);
        zoomSelection.setOnClickListener(v->waveform.focusOnSelection());
        for(int i=0;i<zoom.getChildCount();i++){
            Button control=(Button)zoom.getChildAt(i);
            control.setTextSize(12);
            control.setPadding(dp(8),0,dp(8),0);
        }
        editing.addView(zoom,space(9,8));

        LinearLayout timing=horizontal();
        timing.setBackground(AppleStyle.cardBackground(this));
        AppleStyle.styleCardElevation(timing);
        startButton=button("",false);
        endButton=button("",false);
        for(Button marker:new Button[]{startButton,endButton}){
            AppleStyle.quietAction(marker,false);
            marker.setPadding(dp(8),dp(6),dp(8),dp(6));
        }
        timing.addView(startButton,new LinearLayout.LayoutParams(0,-2,1));
        selection=AppleStyle.label(this,"",14,AppleStyle.INK,true);
        selection.setGravity(Gravity.CENTER);
        selection.setPadding(dp(2),dp(6),dp(2),dp(6));
        timing.addView(selection,new LinearLayout.LayoutParams(0,-1,1));
        timing.addView(endButton,new LinearLayout.LayoutParams(0,-2,1));
        startButton.setOnClickListener(v->editTime(true));
        endButton.setOnClickListener(v->editTime(false));
        editing.addView(timing,space(0,5));
        preciseCut=new CheckBox(this);
        preciseCut.setText("정밀하게 자르기 · 파일 용량이 커질 수 있어요");
        preciseCut.setTextColor(AppleStyle.INK);
        preciseCut.setTextSize(14);
        preciseCut.setTypeface(AppleStyle.font(this,false));
        preciseCut.setChecked(false);
        preciseCut.setButtonTintList(new android.content.res.ColorStateList(
            new int[][]{new int[]{android.R.attr.state_checked},new int[]{}},
            new int[]{AppleStyle.ACCENT,AppleStyle.SECONDARY}));
        editing.addView(preciseCut,space(9,0));
        TextView instructions=label("시작과 끝을 누르면 시간을 입력할 수 있어요.",12);
        instructions.setTextColor(AppleStyle.SECONDARY);
        instructions.setPadding(dp(3),dp(8),dp(3),dp(8));
        editing.addView(instructions);

        footer=vertical();
        footer.setPadding(dp(16),dp(9),dp(16),dp(14));
        footer.setBackgroundColor(AppleStyle.SURFACE);
        View divider=new View(this);
        footerDivider=divider;
        divider.setBackgroundColor(AppleStyle.SEPARATOR);
        screen.addView(divider,new LinearLayout.LayoutParams(-1,Math.max(1,dp(1))));
        status=label("편집할 음성 파일을 선택해 주세요.",12);
        status.setTextColor(AppleStyle.SECONDARY);
        status.setMaxLines(2);
        LinearLayout statusRow=horizontal();
        statusRow.setGravity(Gravity.CENTER_VERTICAL);
        statusRow.addView(status,new LinearLayout.LayoutParams(0,-2,1));
        resultButton=button("편집본 보기",false);
        AppleStyle.quietAction(resultButton,false);
        resultButton.setTextColor(AppleStyle.ACCENT);
        resultButton.setVisibility(View.GONE);
        resultButton.setOnClickListener(v->openSavedResult());
        statusRow.addView(resultButton,new LinearLayout.LayoutParams(-2,dp(48)));
        footer.addView(statusRow,space(0,7));
        LinearLayout transport=horizontal();
        undoButton=LogosIcons.button(this, LogosIcons.Icon.UNDO, "이전 편집으로 돌아가기");
        undoButton.setOnClickListener(v->applyHistory(false));
        transport.addView(undoButton,new LinearLayout.LayoutParams(dp(58),dp(48)));
        previewButton=button("재생",false);
        labelPreview("재생");
        previewButton.setOnClickListener(v->togglePreview());
        LinearLayout.LayoutParams playLp=new LinearLayout.LayoutParams(0,dp(48),1);
        playLp.leftMargin=dp(7);playLp.rightMargin=dp(7);transport.addView(previewButton,playLp);
        redoButton=LogosIcons.button(this, LogosIcons.Icon.REDO, "다음 편집으로 다시 실행");
        redoButton.setOnClickListener(v->applyHistory(true));
        transport.addView(redoButton,new LinearLayout.LayoutParams(dp(58),dp(48)));
        footer.addView(transport,space(0,7));
        LinearLayout actions=horizontal();
        exportButton=button("선택 구간 저장",true);
        exportButton.setContentDescription("선택 구간 저장");
        exportButton.setOnClickListener(v->saveTrim());
        exportButton.setTextSize(13);
        actions.addView(exportButton,new LinearLayout.LayoutParams(0,dp(48),1));
        shareButton=button("NotebookLM으로 보내기",false);
        shareButton.setOnClickListener(v->share());
        shareButton.setTextSize(13);
        LinearLayout.LayoutParams shareLp=new LinearLayout.LayoutParams(0,dp(48),1);
        shareLp.leftMargin=dp(7);actions.addView(shareButton,shareLp);
        footer.addView(actions);
        screen.addView(footer,new LinearLayout.LayoutParams(-1,-2));
        showEditor(false);
        updateSelection();updateHistoryControls();
    }
    private void showEditor(boolean ready){
        int visibility=ready?View.VISIBLE:View.GONE;
        editing.setVisibility(visibility);footer.setVisibility(visibility);footerDivider.setVisibility(visibility);
        chooseFile.setText(ready?"파일 바꾸기":"음성 파일 선택");
        AppleStyle.accent(chooseFile,!ready);
    }

    private String shortTime(long ms){
        long t=Math.max(0,ms/1000);
        return t>=3600?String.format(Locale.US,"%d:%02d:%02d",t/3600,(t/60)%60,t%60):
            String.format(Locale.US,"%02d:%02d",t/60,t%60);
    }
    private String time(long ms){
        long t=Math.max(0,ms);
        return String.format(Locale.US,"%02d:%02d:%02d.%03d",
            t/3600000,(t/60000)%60,(t/1000)%60,t%1000);
    }
    private long parseTime(String value){
        String[] tokens=value.trim().split(":");
        if(tokens.length!=3)throw new IllegalArgumentException("시:분:초.밀리초 형식으로 입력해 주세요");
        int hours=Integer.parseInt(tokens[0]);
        int minutes=Integer.parseInt(tokens[1]);
        String[] seconds=tokens[2].split("\\.",2);
        int secs=Integer.parseInt(seconds[0]);
        if(minutes<0||minutes>=60||secs<0||secs>=60||hours<0)
            throw new IllegalArgumentException("시간 값이 올바르지 않아요");
        int millis=0;
        if(seconds.length>1){
            String frac=(seconds[1]+"000").substring(0,3);
            millis=Integer.parseInt(frac);
        }
        return hours*3600000L+minutes*60000L+secs*1000L+millis;
    }
    private void updateSelection(){
        if(startButton==null||waveform==null)return;
        if((preview!=null||previewTask!=null)&&
            (waveform.startMs()!=previewStartMs||waveform.endMs()!=previewEndMs))stopPreview();
        if(lastSaved!=null&&(waveform.startMs()!=savedStartMs||waveform.endMs()!=savedEndMs)){
            lastSaved=null;
            if(status!=null&&!busy)status.setText("선택 구간이 바뀌었어요. 전송하려면 다시 저장해 주세요.");
        }
        startButton.setText("시작 "+time(waveform.startMs()));
        startButton.setContentDescription("시작 "+time(waveform.startMs()));
        endButton.setText("끝 "+time(waveform.endMs()));
        endButton.setContentDescription("끝 "+time(waveform.endMs()));
        selection.setText("선택 길이\n"+shortTime(waveform.endMs()-waveform.startMs()));
        resultButton.setVisibility(lastSaved!=null?View.VISIBLE:View.GONE);
        resultButton.setEnabled(!busy);
        if(shareButton!=null){
            boolean changed=waveform.startMs()>0||waveform.endMs()<durationMs;
            shareButton.setText("NotebookLM에 보내기");
            shareButton.setContentDescription(lastSaved!=null?"편집본 NotebookLM으로 보내기":
                changed?"선택 구간 저장 후 NotebookLM으로 보내기":"원본 파일 NotebookLM으로 보내기");
        }
    }
    private void recordSelection(){
        if(!metadataReady)return;
        history.record(waveform.startMs(),waveform.endMs());
        updateHistoryControls();
    }
    private void updateHistoryControls(){
        boolean available=metadataReady&&!busy;
        if(undoButton!=null)undoButton.setEnabled(available&&history.canUndo());
        if(redoButton!=null)redoButton.setEnabled(available&&history.canRedo());
        if(previewButton!=null)previewButton.setEnabled(available);
    }
    private void applyHistory(boolean redo){
        SelectionHistory.Range state=redo?history.redo():history.undo();
        if(state==null)return;
        stopPreview();waveform.setSelection(state.startMs,state.endMs);
        waveform.focusOnSelection();updateHistoryControls();
    }
    private void editTime(boolean start){
        EditText input=new EditText(this);
        input.setSingleLine(true);
        input.setTypeface(AppleStyle.font(this,false));
        input.setText(time(start?waveform.startMs():waveform.endMs()));
        input.selectAll();
        int padding=dp(20);input.setPadding(padding,dp(12),padding,dp(12));
        AppleStyle.dialogBuilder(this,start?"시작 시간 정확히 입력":"끝 시간 정확히 입력")
            .setMessage("시·분·초 순서로 입력해 주세요. 예를 들어 00:01:23.450")
            .setView(input)
            .setNegativeButton("취소",null)
            .setPositiveButton("적용",(d,which)->{
                try{
                    long t=parseTime(input.getText().toString());
                    if(t>durationMs || t<0)throw new IllegalArgumentException("파일 길이를 벗어났어요");
                    if(start)waveform.setSelection(Math.min(t,waveform.endMs()-1),waveform.endMs());
                    else waveform.setSelection(waveform.startMs(),Math.max(t,waveform.startMs()+1));
                    recordSelection();waveform.focusOnSelection();
                }catch(Exception e){toast("시간 형식을 확인해 주세요. 예를 들어 00:01:23.450");}
            }).show();
    }
    private void toast(String message){
        Toast.makeText(this,message,Toast.LENGTH_LONG).show();
    }
    private void pick(){
        Intent picker=new Intent(Intent.ACTION_OPEN_DOCUMENT);
        picker.addCategory(Intent.CATEGORY_OPENABLE);
        picker.setType("audio/*");
        picker.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try{startActivityForResult(picker,PICK_AUDIO);}
        catch(Exception e){toast("파일 선택 화면을 열 수 없어요");}
    }
    @Override protected void onActivityResult(int request,int result,Intent data){
        super.onActivityResult(request,result,data);
        if(request==PICK_AUDIO && result==RESULT_OK && data!=null&&data.getData()!=null){
            restoreSelectionStart=-1;restoreSelectionEnd=-1;
            openAudio(data.getData(),null);
        }
    }
    private String fileName(Uri uri){
        if(uri==null)return "음악 파일";
        try(Cursor c=getContentResolver().query(uri,
            new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){
            if(c!=null&&c.moveToFirst())return c.getString(0);
        }catch(Exception ignored){}
        return uri.getLastPathSegment()==null?"음악 파일":uri.getLastPathSegment();
    }
    private void openAudio(Uri uri,String name){
        stopPreview();
        if(previewFile!=null){previewFile.delete();previewFile=null;}
        final long revision=++sourceRevision;
        if(analysis!=null)analysis.cancel(true);
        source=uri;sourceName=name==null?fileName(uri):name;lastSaved=null;
        savedStartMs=-1;savedEndMs=-1;
        durationMs=1;metadataReady=false;sourceInfo=null;sourceTags=null;
        waveform.setWaveform(new float[0],durationMs);
        waveform.setEnabled(false);updateHistoryControls();
        showEditor(false);
        filename.setGravity(Gravity.START);filename.setText("파일을 여는 중… · "+sourceName);
        waveformStatus.setText("파일 정보를 확인하고 있어요...");
        status.setText("파일을 열고 있어요…");
        busy=true;exportButton.setEnabled(false);shareButton.setEnabled(false);
        analysis=waveformJobs.submit(()->{
            try{
                AudioClipEngine.Info info=AudioClipEngine.probe(this,uri);
                Mp3Tags tags="audio/mpeg".equals(info.mime)?AudioClipEngine.readMp3Tags(this,uri):null;
                handler.post(()->{
                    if(!isCurrentSource(revision,uri))return;
                    durationMs=info.durationMs;sourceInfo=info;sourceTags=tags;
                    waveform.setWaveform(new float[0],durationMs);
                    if(restoreSelectionStart>=0&&restoreSelectionEnd>restoreSelectionStart){
                        waveform.setSelection(restoreSelectionStart,restoreSelectionEnd);
                        waveform.focusOnSelection();
                        history.reset(waveform.startMs(),waveform.endMs());
                        restoreSelectionStart=-1;restoreSelectionEnd=-1;
                    }else{
                        waveform.showBeginning();history.reset(0,durationMs);
                    }
                    waveform.setEnabled(true);metadataReady=true;
                    java.util.regex.Matcher automatic=RecordingNamePolicy.AUTO_FILE.matcher(sourceName);
                    filename.setText(automatic.matches()?automatic.group(1)+" · "+automatic.group(2):sourceName);
                    filename.setContentDescription("원본 · "+sourceName+" · "+shortTime(durationMs));
                    showEditor(true);
                    busy=false;exportButton.setEnabled(true);shareButton.setEnabled(true);
                    updateHistoryControls();updateSelection();
                    waveformStatus.setText(durationMs>120000?
                        "앞부분부터 보여드려요. 전체를 누르면 파일 전체를 볼 수 있어요.":
                        "파형을 불러오고 있어요…");
                    status.setText("파형을 불러오는 동안에도 편집할 수 있어요.");
                });
                AudioClipEngine.Scan scanned=AudioClipEngine.scanProgressively(this,uri,info,
                    (peaks,totalPeaks,decodedMs,percent,hasSignal)->handler.post(()->{
                        if(!isCurrentSource(revision,uri))return;
                        waveform.updateWaveform(peaks,totalPeaks,percent,hasSignal);
                        waveformStatus.setText(percent>=100?
                            "파형 분석 완료 · 전체를 누르면 파일 전체를 볼 수 있어요":
                            "파형 분석 "+percent+"% · "+time(decodedMs)+" / "+time(durationMs));
                    }));
                handler.post(()->{
                    if(!isCurrentSource(revision,uri))return;
                    // Progress updates do not reset a selection made while scanning.
                    waveform.updateWaveform(scanned.peaks,scanned.peaks.length,100,scanned.hasSignal);
                    waveformStatus.setText("파형 분석 완료 · 전체를 누르면 파일 전체를 볼 수 있어요");
                    if(!busy&&lastSaved==null&&status.getText().toString().startsWith("파형을 불러오는 동안에도"))
                        status.setText("편집할 구간의 시작과 끝을 정해 주세요.");
                });
            }catch(Exception e){
                handler.post(()->{
                    if(!isCurrentSource(revision,uri))return;
                    AppLog.w("LogosboxAudioEditor","Could not load the waveform",e);
                    waveformStatus.setText("파형 분석 실패 · 소리 모양을 표시할 수 없어요.");
                    if(!metadataReady){
                        filename.setText("파일을 열지 못했어요. 다른 음성 파일을 선택해 주세요.");
                        status.setText("파일을 열지 못했어요. 다시 선택하거나 다른 파일을 열어 보세요.");
                        busy=false;exportButton.setEnabled(false);shareButton.setEnabled(true);
                        updateHistoryControls();
                    }else if(!busy){
                        status.setText("파형이 표시되지 않아도 구간을 골라 미리 들을 수 있어요.");
                    }
                });
            }
        });
    }
    private boolean isCurrentSource(long revision,Uri uri){
        return revision==sourceRevision && uri.equals(source) && !isFinishing() && !isDestroyed();
    }
    private void togglePreview(){
        if(previewTask!=null){stopPreview();status.setText("재생 준비를 취소했어요.");return;}
        if(preview!=null){
            if(!previewPrepared){stopPreview();return;}
            try{
                if(preview.isPlaying()){
                    preview.pause();handler.removeCallbacks(previewTick);
                    labelPreview("이어 듣기");
                }else{
                    preview.start();handler.post(previewTick);labelPreview("일시정지");
                }
            }catch(Exception e){stopPreview();toast("재생을 계속할 수 없어요");}
            return;
        }
        if(source==null||busy||!metadataReady){toast("파일을 연 뒤 재생해 주세요");return;}
        PlaybackSessionService playback=PlaybackSessionService.get();
        if(playback!=null&&playback.isPlaying())playback.userPause();
        previewStartMs=waveform.startMs();previewEndMs=waveform.endMs();
        if(sourceInfo!=null&&sourceInfo.legacyGrouped&&previewFile==null){
            final Uri uri=source;final long revision=sourceRevision,request=++previewRevision;
            final AudioClipEngine.Info info=sourceInfo;
            labelPreview("준비 취소");
            status.setText("기존 녹음을 재생할 수 있도록 준비 중이에요...");
            previewTask=previewJobs.submit(()->{
                try{
                    final int[] last={-1};
                    File file=AudioClipEngine.makeLegacyPreview(this,uri,info,p->{
                        int step=p/10;
                        if(step!=last[0]){
                            last[0]=step;handler.post(()->{
                                if(isCurrentSource(revision,uri)&&request==previewRevision)
                                    status.setText("기존 녹음 재생 준비 중 "+p+"%");
                            });
                        }
                    });
                    if(Thread.currentThread().isInterrupted()){if(file!=null)file.delete();return;}
                    handler.post(()->{
                        if(!isCurrentSource(revision,uri)||request!=previewRevision){
                            if(file!=null)file.delete();return;
                        }
                        previewTask=null;previewFile=file;
                        status.setText("미리 들을 준비가 됐어요.");
                        startPreviewMedia();
                    });
                }catch(Exception error){handler.post(()->{
                    if(!isCurrentSource(revision,uri)||request!=previewRevision)return;
                    previewTask=null;labelPreview("재생");
                    AppLog.e("LogosboxAudioEditor","Preview preparation failed",error);
                    status.setText("미리 듣기를 준비하지 못했어요. 파일을 다시 열어 주세요.");
                });}
            });
            return;
        }
        startPreviewMedia();
    }
    private void startPreviewMedia(){
        try{
            MediaPlayer player=new MediaPlayer();
            preview=player;previewPrepared=false;
            labelPreview("준비 취소");
            player.setAudioAttributes(new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
            if(previewFile!=null)player.setDataSource(previewFile.getAbsolutePath());
            else player.setDataSource(this,source);
            player.setOnSeekCompleteListener(p->{
                if(preview==p)try{p.start();labelPreview("일시정지");handler.post(previewTick);}
                catch(Exception e){stopPreview();}
            });
            player.setOnPreparedListener(p->{
                if(preview!=p)return;
                try{
                    previewPrepared=true;labelPreview("일시정지");
                    long s=waveform.startMs();
                    if(s>0)p.seekTo((int)Math.min(Integer.MAX_VALUE,s));
                    else{p.start();handler.post(previewTick);}
                }catch(Exception e){stopPreview();}
            });
            player.setOnCompletionListener(p->stopPreview());
            player.setOnErrorListener((p,w,ex)->{
                if(preview==p){handler.post(()->toast("이 오디오를 재생할 수 없어요"));stopPreview();}
                return true;
            });
            player.prepareAsync();
        }catch(Exception e){stopPreview();toast("미리 들을 수 없어요. 파일을 다시 열어 보세요.");}
    }
    /** Visible label stays plain Korean. QA matches the symbol form in the description. */
    private void labelPreview(String label){
        if(previewButton==null)return;
        previewButton.setText(label);
        String described=label;
        if("재생".equals(label))described="▶ 재생";
        else if("일시정지".equals(label))described="Ⅱ 일시정지";
        else if("이어 듣기".equals(label))described="▶ 이어 듣기";
        previewButton.setContentDescription(described);
    }
    private void stopPreview(){
        previewRevision++;
        if(previewTask!=null){previewTask.cancel(true);previewTask=null;}
        handler.removeCallbacks(previewTick);
        if(preview!=null){
            try{preview.reset();preview.release();}catch(Exception ignored){}
            preview=null;
        }
        previewPrepared=false;
        if(waveform!=null)waveform.setPlayhead(-1);
        if(previewButton!=null)labelPreview("재생");
    }
    private void saveTrim(){
        if(busy||source==null||!metadataReady){toast("파일 정보를 확인한 뒤 저장해 주세요");return;}
        if(waveform.endMs()-waveform.startMs()<100){toast("100ms 이상 선택해 주세요");return;}
        if(sourceInfo!=null&&"audio/mpeg".equals(sourceInfo.mime)&&!preciseCut.isChecked()){
            editMp3Tags();return;
        }
        saveTrimWithTags(null);
    }
    private EditText tagField(LinearLayout form,String hint,String value){
        TextView name=label(hint,12);name.setTextColor(AppleStyle.SECONDARY);
        name.setPadding(0,dp(8),0,dp(2));form.addView(name);
        EditText input=new EditText(this);
        input.setSingleLine(true);input.setText(value==null?"":value);
        input.setTextSize(15);input.setHint(hint);
        input.setTypeface(AppleStyle.font(this,false));
        input.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(200)});
        form.addView(input,new LinearLayout.LayoutParams(-1,dp(48)));
        return input;
    }
    private void editMp3Tags(){
        final Mp3Tags original=sourceTags==null?new Mp3Tags("","","","","","",null):sourceTags;
        ScrollView scroll=new ScrollView(this);
        LinearLayout form=vertical();form.setPadding(dp(22),dp(6),dp(22),dp(12));
        scroll.addView(form);
        EditText title=tagField(form,"제목",original.title);
        EditText artist=tagField(form,"아티스트 / 설교자",original.artist);
        EditText album=tagField(form,"앨범 / 예배",original.album);
        EditText year=tagField(form,"연도",original.year);
        EditText genre=tagField(form,"장르",original.genre);
        EditText track=tagField(form,"트랙 번호",original.track);
        AlertDialog dialog=AppleStyle.dialogBuilder(this,"MP3 정보와 저장")
            .setMessage("제목과 아티스트 등은 새 파일에만 저장돼요.")
            .setView(scroll).setNegativeButton("취소",null)
            .setNeutralButton("기존 정보로 저장",(d,w)->saveTrimWithTags(original))
            .setPositiveButton("저장",(d,w)->{
                Mp3Tags updated=new Mp3Tags(title.getText().toString(),artist.getText().toString(),
                    album.getText().toString(),year.getText().toString(),genre.getText().toString(),
                    track.getText().toString(),original.artwork);
                sourceTags=updated;saveTrimWithTags(updated);
            }).create();
        dialog.setOnShowListener(ignored->{
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setTextColor(AppleStyle.ACCENT);
            dialog.getButton(AlertDialog.BUTTON_NEGATIVE).setTextColor(AppleStyle.SECONDARY);
            dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setTextColor(AppleStyle.SECONDARY);
        });
        dialog.show();
    }
    private void saveTrimWithTags(Mp3Tags tags){
        stopPreview();
        busy=true;exportButton.setEnabled(false);shareButton.setEnabled(false);
        updateHistoryControls();
        final Uri uri=source;
        final long revision=sourceRevision;
        final String name=sourceName;
        final long begin=waveform.startMs(),end=waveform.endMs();
        final boolean precise=preciseCut.isChecked();
        status.setText("선택한 구간 저장 중...");
        jobs.submit(()->{
            try{
                AudioClipEngine.Saved saved=AudioClipEngine.trim(this,uri,name,begin,end,precise,tags,
                    p->{if(p%10==0)handler.post(()->{
                        if(isCurrentSource(revision,uri)&&status!=null)
                            status.setText("선택 구간 저장 중 "+p+"%");
                    });});
                handler.post(()->{
                    if(!isCurrentSource(revision,uri))return;
                    boolean sameSelection=waveform.startMs()==begin&&waveform.endMs()==end;
                    lastSaved=sameSelection?saved:null;
                    savedStartMs=begin;savedEndMs=end;
                    busy=false;exportButton.setEnabled(true);
                    shareButton.setEnabled(true);
                    updateSelection();updateHistoryControls();
                    status.setText(sameSelection?
                        "저장 완료 · 편집본을 보관함에 저장했어요.":
                        "이전 구간은 저장됐어요. 현재 선택한 구간은 다시 저장해 주세요.");
                    toast("편집한 파일을 저장했어요");
                });
            }catch(Exception error){
                handler.post(()->{
                    if(!isCurrentSource(revision,uri))return;
                    busy=false;exportButton.setEnabled(true);shareButton.setEnabled(true);
                    updateHistoryControls();
                    AppLog.e("LogosboxAudioEditor","Saving edit failed",error);
                    status.setText("저장하지 못했어요. 저장 공간을 확인하고 다시 시도해 주세요.");
                });
            }
        });
    }
    private void openSavedResult(){
        if(lastSaved==null||busy)return;
        Intent result=new Intent(this,RecordingNameActivity.class);
        result.putExtra(RecordingNameActivity.EXTRA_DIRECT_URI,lastSaved.uri.toString());
        result.putExtra(RecordingNameActivity.EXTRA_DIRECT_NAME,lastSaved.name);
        result.putExtra(RecordingNameActivity.EXTRA_DIRECT_MIME,lastSaved.mime);
        result.putExtra(RecordingNameActivity.EXTRA_SHOW_RESULT,true);
        LogosMotion.start(this,result);
    }

    private void share(){
        if(source==null)return;
        if(busy){toast("작업이 끝난 뒤 전송해 주세요");return;}
        if(lastSaved==null){
            if(waveform.startMs()>0||waveform.endMs()<durationMs){
                AppleStyle.dialogBuilder(this,"선택 구간을 먼저 저장해 주세요")
                    .setMessage("현재 선택한 구간을 저장한 뒤 NotebookLM으로 보낼 수 있어요.")
                    .setNegativeButton("저장 없이 취소",null)
                    .setPositiveButton("선택 구간 저장",(d,w)->saveTrim()).show();
                return;
            }
            final Uri original=source;
            final String originalName=sourceName;
            AppleStyle.dialogBuilder(this,"원본 전체를 보낼까요?")
                .setMessage(originalName+"\n\nNotebookLM 앱에서 노트북을 선택하고 업로드해 주세요.")
                .setNegativeButton("취소",null)
                .setPositiveButton("원본 보내기",(d,w)->{
                    try{
                        String mime=getContentResolver().getType(original);
                        LogosMotion.start(this,NotebookShare.mediaIntent(this,original,mime,originalName));
                    }catch(Exception error){toast("원본 파일을 열 수 없어요");}
                }).show();
            return;
        }
        LogosMotion.start(this,NotebookShare.mediaIntent(this,lastSaved.uri,lastSaved.mime,lastSaved.name));
    }
    @Override public void onBackPressed(){
        stopPreview();
        LogosNavigation.backOrHome(this);
    }
    @Override protected void onSaveInstanceState(Bundle out){
        if(source!=null){
            out.putString("theme_editor_uri",source.toString());
            out.putString("theme_editor_name",sourceName);
        }
        if(metadataReady&&waveform!=null){
            out.putLong("theme_editor_start",waveform.startMs());
            out.putLong("theme_editor_end",waveform.endMs());
        }else if(restoreSelectionStart>=0){
            out.putLong("theme_editor_start",restoreSelectionStart);
            out.putLong("theme_editor_end",restoreSelectionEnd);
        }
        if(preciseCut!=null)out.putBoolean("theme_editor_precise",preciseCut.isChecked());
        super.onSaveInstanceState(out);
    }
    @Override protected void onResume(){
        super.onResume();
        if(AppleStyle.refreshIfChanged(this,renderedDark))return;
        miniPlayback.onResume();
    }

    @Override protected void onPause(){
        miniPlayback.onPause();
        stopPreview();super.onPause();
    }

    @Override protected void onStop(){
        miniPlayback.onStop();
        super.onStop();
    }

    @Override protected void onDestroy(){
        stopPreview();if(analysis!=null)analysis.cancel(true);
        if(previewFile!=null){previewFile.delete();previewFile=null;}
        waveformJobs.shutdownNow();previewJobs.shutdownNow();jobs.shutdownNow();handler.removeCallbacksAndMessages(null);
        super.onDestroy();
    }
}

