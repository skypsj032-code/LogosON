package com.church.recordmod;

import android.app.Activity;
import android.app.AlarmManager;
import android.app.AlertDialog;
import android.app.DatePickerDialog;
import android.app.TimePickerDialog;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Intent;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.net.Uri;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;
import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** User-facing schedules: date, time, duration, weekly/daily, video/audio. */
public final class RecordingScheduleActivity extends Activity {
    private boolean renderedDark;
    private final Calendar chosen=Calendar.getInstance();
    private int minutes=120;
    private String mode="video";
    private String repeat=ScheduledRecordingManager.ONCE;
    private boolean wait=true;
    private LinearLayout root;
    private TextView summary,repeatView,durationView,durationLabel;
    private TextView slotDate,slotStart,slotEnd,slotEndLabel,slotDetail;
    private LinearLayout modeBar;
    private boolean opened=false;

    @Override public void onCreate(Bundle b){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(b);
        AppSettings.applyOrientation(this);
        AppleStyle.window(this);
        // A user configuring timed recording should know whether Android can
        // actually show its start/progress/completion notifications.
        if(Build.VERSION.SDK_INT>=33 &&
           checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=
               android.content.pm.PackageManager.PERMISSION_GRANTED){
            requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},6201);
        }
        chosen.setTimeInMillis(System.currentTimeMillis()+3600000L);
        chosen.set(Calendar.SECOND,0);
        chosen.set(Calendar.MILLISECOND,0);
        if(b!=null){
            chosen.setTimeInMillis(b.getLong("draft_start",chosen.getTimeInMillis()));
            minutes=b.getInt("draft_duration",minutes);
            mode=b.getString("draft_mode",mode);
            repeat=b.getString("draft_repeat",repeat);
            wait=b.getBoolean("draft_wait",wait);
        }
        render();
    }
    @Override protected void onSaveInstanceState(Bundle out){
        super.onSaveInstanceState(out);
        out.putLong("draft_start",chosen.getTimeInMillis());
        out.putInt("draft_duration",minutes);
        out.putString("draft_mode",mode);
        out.putString("draft_repeat",repeat);
        out.putBoolean("draft_wait",wait);
    }
    @Override public void onBackPressed(){
        LogosNavigation.backOrHome(this);
    }
    @Override public void onResume(){
        super.onResume();
        if(AppleStyle.refreshIfChanged(this,renderedDark))return;
        if(opened)render();
        opened=true;
    }
    private int dp(int x){return (int)(x*getResources().getDisplayMetrics().density+0.5f);}
    private TextView label(String text,int size,int color){
        TextView t=new TextView(this);
        t.setText(text);t.setTextSize(size);t.setTextColor(color);
        return t;
    }
    private LinearLayout.LayoutParams block(int top,int bottom){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);p.bottomMargin=dp(bottom);
        return p;
    }
    private Button button(String text){
        return AppleStyle.button(this,text,false);
    }
    private String stamp(long millis){
        return new SimpleDateFormat("yyyy-MM-dd (E) HH:mm",Locale.KOREA)
            .format(new Date(millis));
    }
    private void render(){
        ScrollView scroll=new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(AppleStyle.CANVAS);
        root=new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(24),dp(6),dp(24),dp(27));
        scroll.addView(root);
        setContentView(scroll);
        root.addView(AppleStyle.screenHeader(this,"녹화·녹음 예약"),block(0,8));

        String lastProblem=ScheduledRecordingManager.lastProblem(this);
        if(lastProblem!=null&&!lastProblem.isEmpty()){
            TextView problem=label("최근 예약 실패\n"+lastProblem,13,AppleStyle.ACCENT);
            problem.setPadding(dp(9),dp(12),dp(9),dp(12));
            problem.setBackground(AppleStyle.rounded(this,AppleStyle.SURFACE,28));
            root.addView(problem,block(1,8));
            Button clearProblem=button("실패 기록 확인했어요");
            clearProblem.setOnClickListener(v->{ScheduledRecordingManager.clearLastProblem(this);render();});
            root.addView(clearProblem,AppleStyle.wrapCenter(this,0,8));
        }

        boolean exact=ScheduledRecordingManager.exactAvailable(this);
        if(!exact && Build.VERSION.SDK_INT>=31){
            root.addView(label("알람 권한이 꺼져 있어 예약 시각이 늦어질 수 있어요.",
                13,AppleStyle.ACCENT),block(2,7));
            Button permission=button("알람 및 리마인더 권한 열기");
            permission.setOnClickListener(v->{
                try{
                    Intent i=new Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM);
                    i.setData(Uri.parse("package:"+getPackageName()));
                    startActivity(i);
                }catch(Exception error){
                    Toast.makeText(this,"휴대폰 설정의 ‘앱’, ‘특별한 접근’에서 ‘알람 및 리마인더’를 허용하세요",
                        Toast.LENGTH_LONG).show();
                }
            });
            root.addView(permission,AppleStyle.wrapCenter(this,1,10));
        }

        root.addView(scheduleSummary(),block(5,15));
        root.addView(AppleStyle.label(this,"녹화 방식",14,AppleStyle.INK,true),block(0,6));
        modeBar=new LinearLayout(this);
        AppleStyle.segmentBar(modeBar);
        root.addView(modeBar,block(0,10));
        updateModeBar();
        LinearLayout form=new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setBackground(AppleStyle.rounded(this,AppleStyle.SURFACE,28));
        form.setClipToOutline(true);
        summary=formValue(form,"시작 시각",()->chooseDateTime());
        durationView=formValue(form,"녹화 길이",()->chooseDuration());
        durationLabel=(TextView)((LinearLayout)durationView.getParent()).getChildAt(0);
        repeatView=formValue(form,"반복",()->chooseRepeat());
        root.addView(form,block(0,8));
        updateLabels();

        Switch waiting=new Switch(this);
        waiting.setText("방송 시작까지 기다리기");
        waiting.setTextColor(AppleStyle.INK);
        waiting.setTextSize(14);
        waiting.setMinimumHeight(dp(40));
        waiting.setPadding(dp(13),dp(7),dp(13),dp(7));
        waiting.setSwitchPadding(dp(12));
        waiting.setBackground(AppleStyle.rounded(this,AppleStyle.SURFACE,28));
        waiting.setChecked(wait);
        waiting.setThumbTintList(AppleStyle.switchThumb());
        waiting.setTrackTintList(AppleStyle.switchTrack());
        waiting.setOnCheckedChangeListener((compound,checked)->wait=checked);
        root.addView(waiting,block(2,5));
        TextView note=label(
            "방송이 늦게 시작돼도 예약한 종료 시각까지만 녹음하거나 녹화해요.",
            12,AppleStyle.SECONDARY);
        root.addView(note,block(0,12));

        Button add=button("예약 저장");
        AppleStyle.accent(add,true);
        LogosIcons.start(add,LogosIcons.Icon.CALENDAR);
        add.setOnClickListener(v->{
            try{
                ScheduledRecordingManager.Job job=ScheduledRecordingManager.add(this,
                    chosen.getTimeInMillis(),minutes,repeat,mode,wait);
                Toast.makeText(this,"예약 완료 · "+job.description(),Toast.LENGTH_LONG).show();
                chosen.setTimeInMillis(System.currentTimeMillis()+3600000L);
                chosen.set(Calendar.SECOND,0);
                render();
            }catch(Exception e){
                AppleStyle.dialogBuilder(this,"예약할 수 없어요")
                    .setMessage(e.getMessage()).setPositiveButton("확인",null).show();
            }
        });
        root.addView(add,AppleStyle.wrapCenter(this,1,17));
        TextView listTitle=label("등록된 예약",19,AppleStyle.INK);
        listTitle.setTypeface(null,1);
        root.addView(listTitle,block(7,8));
        List<ScheduledRecordingManager.Job> jobs=ScheduledRecordingManager.list(this);
        if(jobs.isEmpty()){
            TextView empty=AppleStyle.centerLabel(this,"아직 예약된 녹화가 없어요.",13,AppleStyle.SECONDARY,false);
            empty.setPadding(dp(18),dp(36),dp(18),dp(36));
            empty.setBackground(AppleStyle.glass(this,28));
            root.addView(empty,block(4,12));
        }
        for(ScheduledRecordingManager.Job job:jobs){
            LinearLayout item=new LinearLayout(this);
            item.setOrientation(LinearLayout.HORIZONTAL);
            item.setGravity(Gravity.CENTER_VERTICAL);
            item.setPadding(dp(10),dp(10),dp(7),dp(10));
            item.setBackground(AppleStyle.rounded(this,AppleStyle.SURFACE,28));
            long next=ScheduledRecordingManager.nextStart(job,System.currentTimeMillis());
            String when=next>0?stamp(next):"지난 예약";
            TextView entry=label((RecordingService.MODE_AUDIO.equals(job.mode)?"음성":"영상")+
                " · "+when+"\n"+job.durationMinutes+"분 · "+
                (ScheduledRecordingManager.ONCE.equals(job.repeat)?"1회":
                ScheduledRecordingManager.DAILY.equals(job.repeat)?"매일":"매주")+
                (job.waitForLive?" · 방송 시작 대기":""),13,AppleStyle.INK);
            item.addView(entry,new LinearLayout.LayoutParams(0,-2,1));
            Button delete=button("삭제");
            delete.setTextSize(13);
            delete.setOnClickListener(v->AppleStyle.dialogBuilder(this,"예약 삭제")
                .setMessage(job.description()+"\n이 예약을 삭제할까요?")
                .setNegativeButton("취소",null)
                .setPositiveButton("삭제",(dialog,which)->{
                    ScheduledRecordingManager.delete(this,job.id);
                    render();
                }).show());
            item.addView(delete,new LinearLayout.LayoutParams(dp(67),dp(43)));
            root.addView(item,block(0,8));
        }
        Button widget=button("홈 화면 위젯 추가");
        widget.setOnClickListener(v->requestWidget());
        root.addView(widget,AppleStyle.wrapCenter(this,14,7));
        Button battery=button("배터리 제한 설정 확인");
        battery.setOnClickListener(v->{
            try{
                Intent appDetails=new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
                appDetails.setData(Uri.parse("package:"+getPackageName()));
                startActivity(appDetails);
            }catch(Exception error){
                Toast.makeText(this,"휴대폰 설정에서 앱 배터리 제한을 확인해 주세요",
                    Toast.LENGTH_LONG).show();
            }
        });
        root.addView(battery,AppleStyle.wrapCenter(this,2,7));
        root.addView(label("Wi-Fi 전용 녹화가 켜져 있으면 모바일 데이터에서 자동 녹화가 시작되지 않아요. 인터넷·배터리 상태와 방송 서버에 따라 늦어질 수 있어요.",
            12,AppleStyle.SECONDARY),block(7,0));
    }
    private TextView formValue(LinearLayout form,String title,Runnable click){
        if(form.getChildCount()>0){
            View divider=new View(this);
            divider.setBackgroundColor(AppleStyle.SEPARATOR);
            LinearLayout.LayoutParams dividerSize=new LinearLayout.LayoutParams(-1,1);
            dividerSize.setMarginStart(dp(13));
            form.addView(divider,dividerSize);
        }
        LinearLayout row=new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setMinimumHeight(dp(40));
        row.setPadding(dp(13),dp(7),dp(12),dp(7));
        row.setFocusable(true);
        AppleStyle.quietAction(row,false);
        row.addView(label(title,15,AppleStyle.INK),new LinearLayout.LayoutParams(0,-2,2));
        TextView value=label("",14,AppleStyle.SECONDARY);
        value.setGravity(Gravity.END|Gravity.CENTER_VERTICAL);
        value.setPaddingRelative(dp(6),0,0,0);
        LogosIcons.end(value,LogosIcons.Icon.CHEVRON);
        row.addView(value,new LinearLayout.LayoutParams(0,-2,3));
        row.setOnClickListener(v->click.run());
        form.addView(row,new LinearLayout.LayoutParams(-1,-2));
        return value;
    }
    private View scheduleSummary(){
        LinearLayout panel=new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(dp(16),dp(12),dp(16),dp(13));
        panel.setBackground(AppleStyle.rounded(this,AppleStyle.accentSurface(),28));
        slotDate=AppleStyle.label(this,"",15,AppleStyle.INK,true);
        panel.addView(slotDate);
        LinearLayout times=new LinearLayout(this);
        for(boolean ending:new boolean[]{false,true}){
            LinearLayout column=new LinearLayout(this);
            column.setOrientation(LinearLayout.VERTICAL);
            TextView clock=AppleStyle.label(this,"",30,AppleStyle.INK,true);
            clock.setMaxLines(1);
            if(Build.VERSION.SDK_INT>=26)clock.setAutoSizeTextTypeUniformWithConfiguration(
                17,30,1,android.util.TypedValue.COMPLEX_UNIT_SP);
            TextView caption=label(ending?"종료":"시작",13,AppleStyle.SECONDARY);
            column.addView(clock,new LinearLayout.LayoutParams(-1,-2));
            column.addView(caption);
            times.addView(column,new LinearLayout.LayoutParams(0,-2,1));
            if(ending){slotEnd=clock;slotEndLabel=caption;}else slotStart=clock;
        }
        panel.addView(times,block(2,6));
        slotDetail=label("",13,AppleStyle.SECONDARY);
        panel.addView(slotDetail);
        return panel;
    }

    private void updateModeBar(){
        modeBar.removeAllViews();
        boolean audio=RecordingService.MODE_AUDIO.equals(mode);
        AppleStyle.segment(modeBar,"음성 녹음",audio).setOnClickListener(v->setMode(RecordingService.MODE_AUDIO));
        AppleStyle.segment(modeBar,"영상 녹화",!audio).setOnClickListener(v->setMode("video"));
    }

    private void setMode(String selected){
        if(selected.equals(mode))return;
        mode=selected;
        updateModeBar();
        updateLabels();
    }

    private void updateLabels(){
        boolean audio=RecordingService.MODE_AUDIO.equals(mode);
        String cadence=ScheduledRecordingManager.ONCE.equals(repeat)?"한 번":
             ScheduledRecordingManager.DAILY.equals(repeat)?"매일":"매주";
        summary.setText(stamp(chosen.getTimeInMillis()));
        durationLabel.setText(audio?"녹음 길이":"녹화 길이");
        durationView.setText(minutes+"분");
        repeatView.setText(cadence);
        long start=chosen.getTimeInMillis();
        long end=start+java.util.concurrent.TimeUnit.MINUTES.toMillis(minutes);
        SimpleDateFormat day=new SimpleDateFormat("M월 d일 (E)",Locale.KOREA);
        SimpleDateFormat clock=new SimpleDateFormat("HH:mm",Locale.KOREA);
        String dayText=day.format(new Date(start));
        slotDate.setText(dayText);
        slotStart.setText(clock.format(new Date(start)));
        slotEnd.setText(clock.format(new Date(end)));
        Calendar endDay=(Calendar)chosen.clone();
        endDay.setTimeInMillis(end);
        boolean sameDay=chosen.get(Calendar.YEAR)==endDay.get(Calendar.YEAR)&&
            chosen.get(Calendar.DAY_OF_YEAR)==endDay.get(Calendar.DAY_OF_YEAR);
        slotEndLabel.setText(sameDay?"종료":new SimpleDateFormat("yyyy.M.d 종료",Locale.KOREA).format(new Date(end)));
        slotDetail.setText((audio?"음성 녹음":"영상 녹화")+" · "+minutes+"분 · "+cadence);
    }
    private void chooseDateTime(){
        final Calendar temp=(Calendar)chosen.clone();
        DatePickerDialog date=new DatePickerDialog(this,(view,y,m,d)->{
            temp.set(Calendar.YEAR,y);temp.set(Calendar.MONTH,m);
            temp.set(Calendar.DAY_OF_MONTH,d);
            TimePickerDialog time=new TimePickerDialog(this,(picker,h,min)->{
                temp.set(Calendar.HOUR_OF_DAY,h);
                temp.set(Calendar.MINUTE,min);
                temp.set(Calendar.SECOND,0);
                temp.set(Calendar.MILLISECOND,0);
                chosen.setTimeInMillis(temp.getTimeInMillis());
                updateLabels();
            },temp.get(Calendar.HOUR_OF_DAY),temp.get(Calendar.MINUTE),true);
            time.show();
        },temp.get(Calendar.YEAR),temp.get(Calendar.MONTH),temp.get(Calendar.DAY_OF_MONTH));
        date.getDatePicker().setMinDate(System.currentTimeMillis()-1000);
        date.show();
    }
    private void chooseDuration(){
        RecordingDurationDialog.show(this,RecordingService.MODE_AUDIO.equals(mode)?"예약 녹음 길이":"예약 녹화 길이",
            minutes,chosen.getTimeInMillis(),value->{minutes=value;updateLabels();});
    }
    private void chooseRepeat(){
        String[] labels={"한 번만","매일 같은 시각","매주 같은 요일"};
        int selected=ScheduledRecordingManager.DAILY.equals(repeat)?1:
            ScheduledRecordingManager.WEEKLY.equals(repeat)?2:0;
        AppleStyle.dialogBuilder(this,"반복 예약")
            .setSingleChoiceItems(labels,selected,(d,index)->{
                repeat=index==0?ScheduledRecordingManager.ONCE:
                    index==1?ScheduledRecordingManager.DAILY:ScheduledRecordingManager.WEEKLY;
                updateLabels();d.dismiss();
            }).setNegativeButton("취소",null).show();
    }
    private void requestWidget(){
        ChurchQuickWidget.Variant[] options=ChurchQuickWidget.Variant.values();
        String[] labels=new String[options.length];
        for(int i=0;i<options.length;i++)labels[i]=options[i].label;
        AppleStyle.dialogBuilder(this,"홈 화면 위젯 추가")
            .setItems(labels,(dialog,index)->pinWidget(options[index]))
            .setNegativeButton("취소",null).show();
    }
    private void pinWidget(ChurchQuickWidget.Variant variant){
        if(Build.VERSION.SDK_INT>=26){
            try{
                AppWidgetManager mgr=AppWidgetManager.getInstance(this);
                ComponentName widget=new ComponentName(this,variant.provider);
                if(mgr.isRequestPinAppWidgetSupported()&&mgr.requestPinAppWidget(widget,null,null))
                    return;
            }catch(Exception ignored){}
        }
        AppleStyle.dialogBuilder(this,"홈 화면 위젯 추가")
            .setMessage("홈 화면의 빈 곳을 길게 누른 뒤 ‘위젯’을 여세요. 로고스박스에서 원하는 위젯을 고르세요.")
            .setPositiveButton("확인",null).show();
    }
}
