package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.CompoundButton;
import android.widget.LinearLayout;
import android.widget.ImageView;
import android.widget.Toast;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

/**
 * Fully native, phone-friendly settings menu. All options are persisted and
 * read at the point of playback/recording/live/picture-in-picture behaviour.
 */
public class SettingsActivity extends Activity {
    private boolean renderedDark;

    private LinearLayout root,group;
    private boolean groupOpen;
    private final MiniPlaybackShell miniPlayback = new MiniPlaybackShell(this);
    private Button widgetLengthButton;
    private Button audioLengthButton;

    @Override public void onCreate(Bundle saved){
        renderedDark=AppleStyle.prepare(this);
        super.onCreate(saved);
        AppSettings.applyOrientation(this);
        AppleStyle.window(this);
        showMenu();
    }
    @Override public void onBackPressed(){
        LogosNavigation.backOrHome(this);
    }
    @Override public void onResume(){
        super.onResume();
        if(AppleStyle.refreshIfChanged(this,renderedDark))return;
        miniPlayback.onResume();
        if(audioLengthButton!=null)RecordingDurationDialog.updateAudioSetting(audioLengthButton);
        if(widgetLengthButton!=null)
            widgetLengthButton.setText("홈 위젯 녹화시간 · "+
                AppSettings.widgetDurationLabel(AppSettings.widgetDuration(this)));
    }

    @Override protected void onPause(){
        miniPlayback.onPause();
        super.onPause();
    }

    @Override protected void onStop(){
        miniPlayback.onStop();
        super.onStop();
    }

    private int dp(int n){return (int)(n*getResources().getDisplayMetrics().density+0.5f);}
    private LinearLayout.LayoutParams full(){return new LinearLayout.LayoutParams(-1,-2);}

    private void showMenu(){
        ScrollView scroll=new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(AppleStyle.CANVAS);
        root=new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(16),dp(8),dp(16),dp(28));
        scroll.addView(root);
        LinearLayout page=new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setBackgroundColor(AppleStyle.CANVAS);
        page.addView(AppleStyle.screenHeader(this,"설정"),full());
        page.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        miniPlayback.dock(page);
        setContentView(page);

        section("화면 테마");
        themePicker();

        section("화면 · 재생");
        selection("기본 화면 방향","orientation",
            new String[]{"세로 화면","가로 화면","자동 회전 (기본)"},
            new String[]{"portrait","landscape","auto"},
            "일반 화면에 적용돼요. 전체화면에서는 가로로 볼 수 있어요.");
        toggle("화면을 꺼도 소리 재생","background_audio",true,
            "화면을 잠가도 듣던 방송이 이어져요.");
        toggle("홈으로 나가면 작은 화면으로 보기","pip_home",true,
            "앱을 나가면 영상을 작은 화면으로 계속 봐요.");
        toggle("플레이어에 작은 화면 버튼 표시","pip_button",true,
            "재생 화면에서 작은 화면을 직접 열 수 있어요.");

        section("녹화 · 보관함");
        audioLengthButton=RecordingDurationDialog.audioSetting(this);
        styleSettingRowButton(audioLengthButton,true);
        addSettingRow(audioLengthButton);
        toggle("라이브 영상 녹화","video_record",true,
            "라이브를 영상 파일로 저장해요.");
        toggle("라이브 음성 녹음","audio_record",true,
            "라이브의 소리를 음성 파일로 저장해요.");
        toggle("화면 잠금 중 녹화 유지","background_record",true,
            "화면을 잠그거나 앱을 바꿔도 계속 저장해요.");
        toggle("Wi-Fi에서만 녹화 시작","wifi_only",false,
            "Wi-Fi에 연결되어야 녹화를 시작해요.");
        toggle("Wi-Fi에서만 다운로드","download_wifi_only",false,
            "Wi-Fi가 끊기면 연결될 때까지 다운로드를 기다려요.");
        toggle("녹화·녹음 알림에 자세한 정보 표시","notification_detail",true,
            "진행 알림에서 경과 시간과 파일 크기를 볼 수 있어요.");
        Button library=AppleStyle.button(this,"내 보관함 열기",false);
        styleSettingRowButton(library,true);
        library.setOnClickListener(v->LogosMotion.start(this,
            new android.content.Intent(this,RecordingLibraryActivity.class)));
        addSettingRow(library);

        section("라이브 · 예약");
        toggle("방송 시작까지 자동 대기","live_wait",true,
            "라이브 화면을 열어 두면 방송이 시작됐는지 계속 확인해요.");
        selection("방송 확인 간격","live_interval",
            new String[]{"10초","20초 (기본)","30초","60초","120초"},
            new String[]{"10","20","30","60","120"},
            "기본값인 20초를 권장해요.");
        toggle("자동 예약 녹화 사용","schedule_enabled",true,
            "예약 시각에 녹화를 시도해요. 이 설정을 꺼도 기존 예약은 유지돼요.");
        Button planner=AppleStyle.button(this,"녹화 예약 관리",false);
        styleSettingRowButton(planner,true);
        planner.setOnClickListener(v->LogosMotion.start(this,
            new android.content.Intent(this,RecordingScheduleActivity.class)));
        addSettingRow(planner);
        Button widgetLength=AppleStyle.button(this,
            "홈 위젯 녹화시간 · "+AppSettings.widgetDurationLabel(AppSettings.widgetDuration(this)),
            false);
        styleSettingRowButton(widgetLength,true);
        widgetLength.setOnClickListener(v->LogosMotion.start(this,
            new android.content.Intent(this,WidgetDurationActivity.class)));
        widgetLengthButton=widgetLength;
        addSettingRow(widgetLength);
        selection("라이브 입장 시 자동 녹화","live_auto_record",
            new String[]{"자동 녹화 안 함 (기본)","라이브 영상 녹화","라이브 음성만 녹음"},
            new String[]{"off","video","audio"},
            "라이브 영상이 열렸을 때만 녹화를 시도해요.");

        LinearLayout settingsList=root;
        LinearLayout advanced=new LinearLayout(this);
        advanced.setOrientation(LinearLayout.VERTICAL);
        advanced.setVisibility(View.GONE);
        Button advancedToggle=AppleStyle.button(this,"고급 설정",false);
        styleSettingRowButton(advancedToggle,false);
        LogosIcons.end(advancedToggle,LogosIcons.Icon.CHEVRON);
        advancedToggle.setContentDescription("고급 설정 펼치기");
        advancedToggle.setOnClickListener(v->{
            boolean open=advanced.getVisibility()!=View.VISIBLE;
            advanced.setVisibility(open?View.VISIBLE:View.GONE);
            advancedToggle.setContentDescription(open?"고급 설정 접기":"고급 설정 펼치기");
            LogosIcons.end(advancedToggle,open?LogosIcons.Icon.DOWN:LogosIcons.Icon.CHEVRON);
        });
        LinearLayout advancedCard=AppleStyle.card(this);
        advancedCard.addView(advancedToggle,full());
        settingsList.addView(advancedCard,AppleStyle.fullWidth(this,14,6));
        settingsList.addView(advanced,full());
        root=advanced;
        group=null;
        groupOpen=true;
        if (MobileHomeActivity.hasTvEngine()) selection("영상 재생 방식","playback_engine",
            new String[]{"휴대폰 전용 플레이어 (권장)","기존 TV용 플레이어"},
            new String[]{"mobile","tv"},
            "TV용 플레이어는 모바일 화면과 일부 녹화 기능이 다를 수 있어요.");
        selection("영상 녹화 파일 형식","video_format",
            new String[]{"가능하면 MP4로 저장","방송과 같은 형식으로 저장"},
            new String[]{"mp4","ts"},
            "방송과 같은 형식으로 저장하면 일부 휴대폰에서 재생이 어려울 수 있어요.");
        toggle("추가 플레이어 조작 표시","show_controls",true,
            "재생 화면에 작은 화면과 녹화 옵션을 표시해요.");
        group=null;
        groupOpen=false;
        root=settingsList;
        if(android.os.Build.VERSION.SDK_INT>=33 &&
            checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=
                android.content.pm.PackageManager.PERMISSION_GRANTED){
            group=null;
            groupOpen=true;
            Button permission=AppleStyle.button(this,"알림 권한 허용",false);
            styleSettingRowButton(permission,true);
            permission.setOnClickListener(v->
                requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},4300));
            addSettingRow(permission);
            group=null;
            groupOpen=false;
        }

        section("앱");
        toggle("사용 통계 보내기",AppSettings.USAGE_STATS_SEND,true,
            "앱 사용 수와 검색어를 이름 없이 모아 더 나은 앱을 만드는 데 써요.");
        Button setupGuide=AppleStyle.button(this,"기본 설정 다시 보기",false);
        styleSettingRowButton(setupGuide,true);
        setupGuide.setContentDescription("배터리·알림 기본 설정 화면");
        setupGuide.setOnClickListener(v->{
            AppSettings.prefs(this).edit().putBoolean(RequiredSetup.PREF_FORCE_SHOW,true).apply();
            RequiredSetup.clearSessionDismiss();
            LogosMotion.start(this,new android.content.Intent(this,SetupGuideActivity.class));
        });
        addSettingRow(setupGuide);
        Button sendLog=AppleStyle.button(this,"오류 로그 보내기",false);
        styleSettingRowButton(sendLog,true);
        sendLog.setContentDescription("앱 오류 기록을 파일로 공유");
        sendLog.setOnClickListener(v->shareErrorLog());
        addSettingRow(sendLog);
        Button clearLog=AppleStyle.button(this,"오류 로그 지우기",false);
        styleSettingRowButton(clearLog,false);
        clearLog.setOnClickListener(v->AppleStyle.dialogBuilder(this,"오류 로그를 지울까요?")
            .setMessage("지금까지 기록된 앱 오류 기록만 삭제돼요.")
            .setNegativeButton("취소",null)
            .setPositiveButton("지우기",(dialog,which)->AppLog.clear(this,()->
                Toast.makeText(this,"오류 로그를 지웠어요",Toast.LENGTH_SHORT).show()))
            .show());
        addSettingRow(clearLog);
        group=null;
        groupOpen=false;
        iconChooser();
        group=null;
        groupOpen=true;
        Button reset=AppleStyle.button(this,"설정 초기화",false);
        styleSettingRowButton(reset,false);
        reset.setTextColor(AppleStyle.ACCENT);
        reset.setOnClickListener(v -> AppleStyle.dialogBuilder(this,"설정을 초기화할까요?")
            .setMessage("기본 재생·녹화 설정으로 돌아가요. 녹화 파일은 삭제되지 않아요.")
            .setNegativeButton("취소",null)
            .setPositiveButton("초기화",(dialog,which)->{
                AppSettings.prefs(this).edit().clear().apply();
                FullscreenPlayer.resetPreferences(this);
                ScheduledRecordingManager.rescheduleAll(this);
                ChurchQuickWidget.updateAll(this);
                LauncherIconManager.ensure(this);
                AppSettings.applyOrientation(this);
                recreate();
            }).show());
        addSettingRow(reset);
        group=null;
        groupOpen=false;
        TextView foot=makeText(
            "방송과 휴대폰에 따라 일부 영상은 저장하거나 재생하기 어려울 수 있어요. "+
            "저장한 파일은 보관함에서 확인할 수 있어요.",
            12,AppleStyle.SECONDARY);
        foot.setPadding(dp(4),dp(14),dp(4),dp(8));
        root.addView(foot,full());
    }
    private void styleSettingRowButton(Button button,boolean chevron){
        AppleStyle.rowButton(button);
        button.setTextSize(14);
        button.setTextColor(AppleStyle.INK);
        button.setTypeface(AppleStyle.font(this,true));
        if(chevron)LogosIcons.end(button,LogosIcons.Icon.CHEVRON);
    }
    private void themePicker(){
        String saved=AppSettings.get(this,AppleStyle.THEME_MODE,"system");
        if(!"light".equals(saved)&&!"dark".equals(saved))saved="system";
        LinearLayout card=new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        LinearLayout choices=new LinearLayout(this);
        choices.setOrientation(LinearLayout.HORIZONTAL);
        AppleStyle.segmentBar(choices);
        final String[] ids={"system","light","dark"};
        final String[] labels={"자동","밝게","어둡게"};
        for(int i=0;i<ids.length;i++){
            final String id=ids[i];
            boolean active=id.equals(saved);
            Button choice=AppleStyle.segment(choices,labels[i],active);
            choice.setContentDescription(labels[i]+(active?" 테마 선택됨":" 테마 선택"));
            choice.setOnClickListener(v->{
                if(id.equals(AppSettings.get(this,AppleStyle.THEME_MODE,"system")))return;
                AppSettings.prefs(this).edit().putString(AppleStyle.THEME_MODE,id).apply();
                recreate();
            });
        }
        card.addView(choices,full());
        TextView detail=makeText("자동을 선택하면 휴대폰 화면 설정을 따라 바뀌어요.",12,AppleStyle.SECONDARY);
        detail.setPadding(dp(4),dp(7),dp(4),0);
        card.addView(detail,full());
        LinearLayout.LayoutParams margin=full();margin.bottomMargin=dp(6);
        root.addView(card,margin);
    }
    /**
     * Launcher icon selector: each row is a real Android activity-alias switch,
     * not an in-app preview-only preference.
     */
    private void iconChooser(){
        TextView explanation=makeText(
            "홈 화면 앱 아이콘을 선택하세요. 선택하면 자동 저장되며, 삼성 홈 화면에 반영되기까지 잠시 걸릴 수 있어요.",
            12,AppleStyle.SECONDARY);
        explanation.setPadding(dp(4),dp(14),dp(4),dp(10));
        root.addView(explanation,full());
        String chosen=LauncherIconManager.selected(this);
        LinearLayout pair=new LinearLayout(this);
        pair.setOrientation(LinearLayout.HORIZONTAL);
        for(final String id:new String[]{LauncherIconManager.RECORD,LauncherIconManager.ORIGINAL}){
            boolean selected=id.equals(chosen);
            LinearLayout card=new LinearLayout(this);
            card.setOrientation(LinearLayout.VERTICAL);
            card.setGravity(Gravity.CENTER);
            card.setMinimumHeight(dp(140));
            if(selected){
                android.graphics.drawable.GradientDrawable activeBg=
                    AppleStyle.rounded(this,AppleStyle.SOFT_RED,AppleStyle.CARD);
                activeBg.setStroke(Math.max(2,dp(2)),AppleStyle.ACCENT);
                card.setBackground(AppleStyle.pressable(this,activeBg));
            }else{
                card.setBackground(AppleStyle.pressable(this,AppleStyle.cardBackground(this)));
                AppleStyle.styleCardElevation(card);
            }
            card.setPadding(dp(10),dp(14),dp(10),dp(14));
            ImageView preview=new ImageView(this);
            String asset=LauncherIconManager.RECORD.equals(id)?
                "church_launcher_record":"church_launcher_original";
            int resource=getResources().getIdentifier(asset,"drawable",getPackageName());
            if(resource!=0)preview.setImageResource(resource);
            preview.setScaleType(ImageView.ScaleType.FIT_CENTER);
            card.addView(preview,new LinearLayout.LayoutParams(dp(74),dp(74)));
            TextView label=makeText(LauncherIconManager.RECORD.equals(id)?
                "녹화 표시 (기본)":"원본 스타일",12,AppleStyle.INK);
            label.setTypeface(AppleStyle.font(this,true));
            label.setGravity(Gravity.CENTER);
            label.setPadding(0,dp(8),0,0);
            card.addView(label,new LinearLayout.LayoutParams(-1,-2));
            TextView check=makeText("사용 중",12,AppleStyle.ACCENT);
            check.setTypeface(AppleStyle.font(this,true));
            check.setGravity(Gravity.CENTER);
            check.setVisibility(selected?View.VISIBLE:View.INVISIBLE);
            check.setImportantForAccessibility(selected?View.IMPORTANT_FOR_ACCESSIBILITY_AUTO:View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            card.addView(check,new LinearLayout.LayoutParams(-1,-2));
            LinearLayout.LayoutParams width=new LinearLayout.LayoutParams(0,-2,1);
            width.leftMargin=0;
            width.rightMargin=LauncherIconManager.RECORD.equals(id)?dp(10):0;
            pair.addView(card,width);
            View.OnClickListener switcher=v->{
                android.util.Log.i("ChurchIcon","ICON_UI_CLICK "+id);
                if(LauncherIconManager.choose(this,id)){
                    Toast.makeText(this,"홈 화면 앱 아이콘을 변경했어요",Toast.LENGTH_SHORT).show();
                    showMenu();
                }else{
                    Toast.makeText(this,"아이콘 변경이 실패했어요. 홈 화면 설정을 확인해 주세요.",
                        Toast.LENGTH_LONG).show();
                }
            };
            card.setOnClickListener(switcher);
            preview.setOnClickListener(switcher);
            label.setOnClickListener(switcher);
        }
        LinearLayout.LayoutParams pairSpace=full();
        pairSpace.bottomMargin=dp(10);
        root.addView(pair,pairSpace);
    }

    private void shareErrorLog(){
        AppLog.export(this,(file,error)->{
            if(isFinishing())return;
            if(file==null){
                Toast.makeText(this,"오류 로그를 만들지 못했어요",Toast.LENGTH_LONG).show();
                return;
            }
            try{
                android.net.Uri uri=AppLogProvider.uri(this);
                android.content.Intent send=new android.content.Intent(android.content.Intent.ACTION_SEND)
                    .setType("text/plain")
                    .putExtra(android.content.Intent.EXTRA_STREAM,uri)
                    .putExtra(android.content.Intent.EXTRA_SUBJECT,"로고스박스 오류 로그")
                    .addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
                send.setClipData(android.content.ClipData.newRawUri("logosbox-error-log",uri));
                android.content.Intent chooser=android.content.Intent.createChooser(send,"오류 로그 보내기");
                chooser.addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
                startActivity(chooser);
            }catch(Exception shareError){
                AppLog.w("LogosAppLog","log share failed",shareError);
                Toast.makeText(this,"공유할 앱을 열지 못했어요",Toast.LENGTH_LONG).show();
            }
        });
    }

    private TextView makeText(String value,int size,int color){
        TextView t=new TextView(this);
        t.setText(value);t.setTextColor(color);t.setTextSize(size);
        t.setTypeface(AppleStyle.font(this,false));
        return t;
    }
    private void section(String label){
        group=null;
        groupOpen=true;
        root.addView(AppleStyle.sectionLabel(this,label),full());
    }
    private ViewGroup settingHost(){
        if(groupOpen&&group==null){
            group=AppleStyle.card(this);
            LinearLayout.LayoutParams card=full();
            card.bottomMargin=dp(6);
            root.addView(group,card);
        }
        return group!=null?group:root;
    }
    private void toggle(String label,String key,boolean def,String description){
        LinearLayout card=new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(16),dp(13),dp(16),dp(13));
        AppleStyle.quietAction(card,false);
        LinearLayout head=new LinearLayout(this);
        head.setGravity(Gravity.CENTER_VERTICAL);
        head.setOrientation(LinearLayout.HORIZONTAL);
        TextView title=AppleStyle.label(this,label,14,AppleStyle.INK,true);
        head.addView(title,new LinearLayout.LayoutParams(0,-2,1));
        Switch sw=new Switch(this);
        sw.setContentDescription(label);
        sw.setThumbTintList(AppleStyle.switchThumb());
        sw.setTrackTintList(AppleStyle.switchTrack());
        sw.setChecked(AppSettings.prefs(this).getBoolean(key,def));
        sw.setOnCheckedChangeListener((CompoundButton v,boolean checked)->{
            AppSettings.prefs(this).edit().putBoolean(key,checked).apply();
            if(AppSettings.LIVE_WAIT.equals(key)&&!checked)LiveWaitHooks.cancel();
            if(AppSettings.SCHEDULE_ENABLED.equals(key))ScheduledRecordingManager.rescheduleAll(this);
        });
        head.addView(sw);
        card.addView(head,full());
        TextView detail=AppleStyle.label(this,description,12,AppleStyle.SECONDARY,false);
        detail.setPadding(0,dp(3),0,0);
        card.addView(detail,full());
        addSettingRow(card);
        card.setOnClickListener(v->sw.setChecked(!sw.isChecked()));
    }

    private void addSettingRow(View row){
        ViewGroup host=settingHost();
        if(group!=null&&group.getChildCount()>0)AppleStyle.addDivider(group,16);
        host.addView(row,full());
    }

    private void selection(String label,String key,String[] choices,
                           String[] values,String detail){
        LinearLayout card=new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(16),dp(13),dp(16),dp(13));
        AppleStyle.quietAction(card,false);
        TextView title=AppleStyle.label(this,label,14,AppleStyle.INK,true);
        card.addView(title,full());
        String defaultValue=defaultOption(key);
        TextView current=AppleStyle.label(this,labelFor(key,choices,values),13,AppleStyle.ACCENT,true);
        current.setPadding(0,dp(5),0,dp(3));
        card.addView(current,full());
        card.addView(AppleStyle.label(this,detail,12,AppleStyle.SECONDARY,false),full());
        card.setOnClickListener(v->{
            String saved=AppSettings.get(this,key,defaultValue);
            int selected=0;
            for(int i=0;i<values.length;i++)if(values[i].equals(saved)){selected=i;break;}
            AppleStyle.dialogBuilder(this,label)
                .setSingleChoiceItems(choices,selected,(dialog,index)->{
                    AppSettings.prefs(this).edit().putString(key,values[index]).apply();
                    current.setText(choices[index]);
                    dialog.dismiss();
                    if(AppSettings.ORIENTATION.equals(key)){
                        AppSettings.applyOrientation(this);
                    }
                }).setNegativeButton("취소",null).show();
        });
        card.setFocusable(true);
        addSettingRow(card);
    }
    private static String defaultOption(String key) {
        if(AppSettings.ORIENTATION.equals(key))return AppSettings.ORIENTATION_DEFAULT;
        if(AppSettings.LIVE_INTERVAL.equals(key))return "20";
        if(AppSettings.VIDEO_FORMAT.equals(key))return "mp4";
        return "off";
    }
    private String labelFor(String key,String[] choices,String[] values) {
        String saved=AppSettings.get(this,key,defaultOption(key));
        for(int i=0;i<values.length;i++)if(values[i].equals(saved))return choices[i];
        return choices[0];
    }
}
