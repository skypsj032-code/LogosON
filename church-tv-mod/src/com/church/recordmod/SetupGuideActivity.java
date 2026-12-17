package com.church.recordmod;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** First launch essentials before home. Session-only dismiss via «나중에». */
public final class SetupGuideActivity extends Activity {
    private static final int REQUEST_NOTIFICATION = 7101;
    private boolean renderedDark;
    private LinearLayout checklist;
    private Button primary;
    private Button later;

    @Override public void onCreate(Bundle state) {
        renderedDark = AppleStyle.prepare(this);
        super.onCreate(state);
        AppleStyle.window(this);
        AppSettings.applyOrientation(this);
        build();
        refresh();
    }

    @Override public void onResume() {
        super.onResume();
        if (AppleStyle.refreshIfChanged(this, renderedDark)) return;
        refresh();
    }

    @Override public void onBackPressed() {
        if (RequiredSetup.allComplete(this)) continueToApp(true);
        else {
            RequiredSetup.dismissForSession();
            continueToApp(false);
        }
    }

    @Override public void onRequestPermissionsResult(int request, String[] perms, int[] grants) {
        super.onRequestPermissionsResult(request, perms, grants);
        refresh();
    }

    private int dp(float v) {
        return AppleStyle.dp(this, v);
    }

    private void build() {
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(AppleStyle.CANVAS);
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setPadding(dp(24), dp(20), dp( 24), dp(28));
        TextView title = AppleStyle.label(this, "처음 한 번만 설정해 주세요", 22, AppleStyle.INK, true);
        if (Build.VERSION.SDK_INT >= 28) AppleStyle.accessibilityHeading(title);
        title.setGravity(Gravity.CENTER_HORIZONTAL);
        page.addView(title, new LinearLayout.LayoutParams(-1, -2));
        TextView reason = AppleStyle.label(this,
            "화면을 꺼도 설교 듣기와 녹음이 끊기지 않게 해요.", 15, AppleStyle.SECONDARY, false);
        reason.setGravity(Gravity.CENTER_HORIZONTAL);
        reason.setPadding(0, dp(10), 0, dp(16));
        page.addView(reason, new LinearLayout.LayoutParams(-1, -2));
        checklist = new LinearLayout(this);
        checklist.setOrientation(LinearLayout.VERTICAL);
        page.addView(checklist, new LinearLayout.LayoutParams(-1, -2));
        primary = AppleStyle.button(this, "설정하러 가기", true);
        primary.setTextSize(16);
        primary.setPadding(dp(24), dp(10), dp(24), dp(10));
        
        primary.setOnClickListener(v -> openNextNeeded());
        LinearLayout.LayoutParams primaryP = new LinearLayout.LayoutParams(-2, -2);
        primaryP.gravity = android.view.Gravity.CENTER_HORIZONTAL;
        primaryP.topMargin = dp(18);
        page.addView(primary, primaryP);
        later = AppleStyle.button(this, "나중에", false);
        later.setBackground(null);
        later.setTextColor(AppleStyle.ACCENT);
        
        later.setContentDescription("이번 실행에서만 나중에");
        later.setOnClickListener(v -> {
            RequiredSetup.dismissForSession();
            AppSettings.prefs(this).edit().putBoolean(RequiredSetup.PREF_FORCE_SHOW, false).apply();
            continueToApp(false);
        });
        LinearLayout.LayoutParams laterP = new LinearLayout.LayoutParams(-2, -2);
        laterP.gravity = android.view.Gravity.CENTER_HORIZONTAL;
        laterP.topMargin = dp(8);
        page.addView(later, laterP);
        scroll.addView(page);
        setContentView(scroll);
    }

    private void refresh() {
        checklist.removeAllViews();
        addRow("배터리 최적화 끄기", RequiredSetup.batteryDone(this),
            "절전 모드에서도 백그라운드 재생·녹음을 이어 가려면 배터리 최적화를 꺼 주세요.");
        if (Build.VERSION.SDK_INT >= 33)
            addRow("알림 허용", RequiredSetup.notificationsDone(this),
                "녹화·다운로드·재생 알림을 받을 수 있어요.");
        boolean done = RequiredSetup.allComplete(this);
        primary.setText(done ? "로고스박스 시작" : "설정하러 가기");
        primary.setContentDescription(primary.getText());
        later.setVisibility(done ? View.GONE : View.VISIBLE);
        if (done && !AppSettings.prefs(this).getBoolean(RequiredSetup.PREF_FORCE_SHOW, false))
            continueToApp(true);
    }

    private void addRow(String label, boolean done, String description) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(14), dp(12), dp(14), dp(12));
        row.setBackground(AppleStyle.bordered(this, AppleStyle.SURFACE, 28));
        LinearLayout.LayoutParams rowP = new LinearLayout.LayoutParams(-1, -2);
        rowP.bottomMargin = dp(8);
        TextView mark = AppleStyle.label(this, done ? "✓" : "○", 18,
            done ? AppleStyle.GREEN : AppleStyle.TERTIARY, true);
        mark.setGravity(Gravity.CENTER);
        mark.setTypeface(Typeface.DEFAULT_BOLD);
        mark.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        row.addView(mark, new LinearLayout.LayoutParams(dp(28), -2));
        LinearLayout text = new LinearLayout(this);
        text.setOrientation(LinearLayout.VERTICAL);
        TextView title = AppleStyle.label(this, label, 16, AppleStyle.INK, true);
        TextView detail = AppleStyle.label(this, description, 13, AppleStyle.SECONDARY, false);
        detail.setPadding(0, dp(4), 0, 0);
        text.addView(title);
        text.addView(detail);
        row.addView(text, new LinearLayout.LayoutParams(0, -2, 1));
        String state = done ? "완료됨" : "필요함";
        row.setContentDescription(label + ", " + state);
        checklist.addView(row, rowP);
    }

    private void openNextNeeded() {
        if (RequiredSetup.allComplete(this)) {
            continueToApp(true);
            return;
        }
        if (!RequiredSetup.batteryDone(this)) {
            openBatterySettings();
            return;
        }
        if (Build.VERSION.SDK_INT >= 33 && !RequiredSetup.notificationsDone(this)) {
            requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS}, REQUEST_NOTIFICATION);
        }
    }

    private void openBatterySettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return;
        try {
            Intent direct = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS);
            direct.setData(Uri.parse("package:" + getPackageName()));
            startActivity(direct);
            return;
        } catch (Exception ignored) {}
        try {
            Intent appInfo = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
            appInfo.setData(Uri.parse("package:" + getPackageName()));
            startActivity(appInfo);
        } catch (Exception error) {
            AppLog.w("LogosboxSetup", "Battery settings unavailable", error);
        }
    }

    private void continueToApp(boolean setupComplete) {
        if (setupComplete) {
            RequiredSetup.clearSessionDismiss();
            AppSettings.prefs(this).edit().putBoolean(RequiredSetup.PREF_FORCE_SHOW, false).apply();
        }
        Intent next = CoverDisplayRouting.homeIntent(this);
        next.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        LogosMotion.start(this, next, false);
        finish();
    }
}