package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.os.Bundle;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

/**
 * Settings destination for tapping the home widget's "recording length".
 * A recording length of zero has no app-defined automatic stop. Waiting for
 * the live program is an unrelated, separately configured interval.
 */
public final class WidgetDurationActivity extends Activity {
    private boolean renderedDark;

    private EditText durationInput;
    private EditText waitInput;

    private int dp(int n){
        return (int)(n*getResources().getDisplayMetrics().density+0.5f);
    }
    private TextView label(String message,int size,int color){
        return AppleStyle.label(this,message,size,color,false);
    }
    private Button action(String name){
        return AppleStyle.button(this,name,false);
    }
    private LinearLayout vertical(){
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }
    private LinearLayout.LayoutParams margins(int top,int bottom){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);p.bottomMargin=dp(bottom);
        return p;
    }
    private EditText integerInput(int current,String hint){
        EditText field=new EditText(this);
        field.setSingleLine(true);
        field.setInputType(InputType.TYPE_CLASS_NUMBER);
        field.setTextColor(AppleStyle.INK);
        field.setHintTextColor(AppleStyle.TERTIARY);
        field.setTextSize(15);
        field.setTypeface(AppleStyle.font(this,false));
        field.setSelectAllOnFocus(true);
        field.setText(String.valueOf(current));
        field.setHint(hint);
        field.setMinimumHeight(dp(46));
        field.setPadding(dp(14),dp(10),dp(14),dp(10));
        field.setBackground(AppleStyle.bordered(this,AppleStyle.SURFACE_MUTED,AppleStyle.INPUT));
        return field;
    }

    @Override public void onBackPressed(){
        finish();
    }
    @Override public void onCreate(Bundle state){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(state);
        AppSettings.applyOrientation(this);
        AppleStyle.window(this);
        showEditor();
        if(state!=null){
            if(state.containsKey("theme_widget_duration"))
                durationInput.setText(state.getString("theme_widget_duration",""));
            if(state.containsKey("theme_widget_wait"))
                waitInput.setText(state.getString("theme_widget_wait",""));
        }
    }
    @Override protected void onResume(){
        super.onResume();
        AppleStyle.refreshIfChanged(this,renderedDark);
    }
    @Override protected void onSaveInstanceState(Bundle out){
        if(durationInput!=null)out.putString("theme_widget_duration",durationInput.getText().toString());
        if(waitInput!=null)out.putString("theme_widget_wait",waitInput.getText().toString());
        super.onSaveInstanceState(out);
    }

    private void showEditor(){
        LinearLayout shell=vertical();
        shell.setBackgroundColor(AppleStyle.CANVAS);
        shell.addView(AppleStyle.screenHeader(this,"위젯 녹화 설정"),margins(0,0));
        ScrollView sc=new ScrollView(this);
        sc.setFillViewport(true);
        sc.setBackgroundColor(AppleStyle.CANVAS);
        LinearLayout root=vertical();
        root.setPadding(dp(16),dp(12),dp(16),dp(28));
        sc.addView(root);
        shell.addView(sc,new LinearLayout.LayoutParams(-1,0,1));
        setContentView(shell);
        TextView intro=AppleStyle.label(this,
            "홈 위젯에서 시작하는 라이브 녹화와 녹음에 적용돼요.",
            13,AppleStyle.SECONDARY,false);
        intro.setPadding(dp(4),0,dp(4),0);
        root.addView(intro,margins(0,12));

        LinearLayout lengthCard=AppleStyle.card(this);
        LinearLayout lengthBody=vertical();
        lengthBody.setPadding(dp(16),dp(14),dp(16),dp(12));
        TextView title=AppleStyle.label(this,"녹음·녹화 길이 직접 입력 (분)",15,AppleStyle.INK,true);
        lengthBody.addView(title,margins(0,8));
        durationInput=integerInput(AppSettings.widgetDuration(this),"0 = 무제한");
        lengthBody.addView(durationInput,margins(0,8));
        TextView hint=AppleStyle.label(this,
            "0분이면 직접 멈출 때까지 녹음하거나 녹화해요. 예를 들어 75를 입력하면 방송이 열린 뒤 75분 후에 저장해요.",
            12,AppleStyle.SECONDARY,false);
        lengthBody.addView(hint,margins(0,0));
        lengthCard.addView(lengthBody,margins(0,0));
        AppleStyle.addDivider(lengthCard,16);

        Button presets=action("녹화 시간 빠른 선택");
        AppleStyle.rowButton(presets);
        presets.setTextSize(14);
        presets.setTextColor(AppleStyle.ACCENT);
        presets.setTypeface(AppleStyle.font(this,true));
        LogosIcons.end(presets,LogosIcons.Icon.CHEVRON);
        presets.setOnClickListener(v->{
            int[] minutes={0,30,60,120,180,360,720,1440};
            String[] names={"0분 · 계속 녹화","30분","1시간","2시간","3시간","6시간","12시간","24시간"};
            int selected=-1;
            try{
                selected=java.util.Arrays.binarySearch(minutes,Integer.parseInt(durationInput.getText().toString()));
                if(selected<0)selected=-1;
            }catch(Exception ignored){}
            AppleStyle.dialogBuilder(this,"녹화 길이 빠른 선택")
                .setSingleChoiceItems(names,selected,(dialog,index)->{
                    durationInput.setText(String.valueOf(minutes[index]));
                    dialog.dismiss();
                }).setNegativeButton("취소",null).show();
        });
        lengthCard.addView(presets,margins(0,0));
        root.addView(lengthCard,margins(0,12));

        LinearLayout waitCard=AppleStyle.card(this);
        waitCard.setPadding(dp(16),dp(14),dp(16),dp(14));
        TextView waiting=AppleStyle.label(this,"방송이 시작되기를 기다리는 시간 (분)",15,AppleStyle.INK,true);
        waitCard.addView(waiting,margins(0,8));
        waitInput=integerInput(AppSettings.widgetWaitMinutes(this),"0 = 즉시 확인만");
        waitCard.addView(waitInput,margins(0,8));
        TextView waitDesc=AppleStyle.label(this,
            "방송이 아직 시작되지 않았다면 이 시간 동안 서버 상태를 확인해요. "+
            "0분으로 설정하면 즉시 한 번만 확인해요. 대기 시간은 녹화 길이에 포함되지 않아요.\n"+
            "최대 120분까지 설정할 수 있어요.",
            12,AppleStyle.SECONDARY,false);
        waitCard.addView(waitDesc,margins(0,0));
        root.addView(waitCard,margins(0,14));

        TextView currently=AppleStyle.label(this,
            "현재 위젯: "+AppSettings.widgetDurationLabel(AppSettings.widgetDuration(this))+
            " 녹화 · 방송 시작 대기 "+AppSettings.widgetWaitMinutes(this)+"분",
            12,AppleStyle.SECONDARY,false);
        currently.setPadding(dp(4),0,dp(4),0);
        root.addView(currently,margins(0,10));
        if(RecordingService.activeNow){
            TextView activeWarn=AppleStyle.label(this,
                "현재 녹화가 진행 중이에요. 이 화면에서 변경한 길이는 다음 녹화부터 적용돼요.",
                12,AppleStyle.ACCENT,false);
            activeWarn.setPadding(dp(4),0,dp(4),0);
            root.addView(activeWarn,margins(0,10));
        }

        Button save=action("위젯 설정 저장");
        AppleStyle.accent(save,true);
        save.setOnClickListener(v->save());
        root.addView(save,AppleStyle.fullWidth(this,4,12));
        TextView foot=AppleStyle.label(this,
            "연결 상태, 남은 용량이나 배터리에 따라 일찍 종료될 수 있어요.",
            12,AppleStyle.SECONDARY,false);
        foot.setPadding(dp(4),0,dp(4),0);
        root.addView(foot,margins(4,0));
    }

    private int parse(EditText field,int min,int max,String name){
        String raw=field.getText().toString().trim();
        if(raw.isEmpty())throw new IllegalArgumentException(name+" 값을 입력해 주세요");
        try{
            int value=Integer.parseInt(raw);
            if(value<min||value>max)throw new NumberFormatException();
            return value;
        }catch(NumberFormatException error){
            throw new IllegalArgumentException(max==Integer.MAX_VALUE?
                "0 이상의 분 수를 입력해 주세요.":name+"은 "+min+"~"+max+"분으로 설정해 주세요");
        }
    }
    private void save(){
        try{
            int duration=parse(durationInput,0,Integer.MAX_VALUE,"녹음·녹화 길이");
            int waiting=parse(waitInput,0,120,"방송 시작 대기");
            AppSettings.saveWidgetDuration(this,duration);
            AppSettings.saveWidgetWaitMinutes(this,waiting);
            ChurchQuickWidget.updateAll(this);
            Toast.makeText(this,
                "위젯 설정 저장: "+AppSettings.widgetDurationLabel(duration)+
                " · 라이브 대기 "+waiting+"분",Toast.LENGTH_LONG).show();
            finish();
        }catch(Exception error){
            AppleStyle.dialogBuilder(this,"설정 오류")
                .setMessage(error.getMessage()).setPositiveButton("확인",null).show();
        }
    }
}
