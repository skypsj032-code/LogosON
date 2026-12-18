package com.church.recordmod;

import android.app.Activity;
import android.app.Fragment;
import android.os.Handler;
import android.os.Looper;
import android.graphics.Color;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.lang.ref.WeakReference;
import java.lang.reflect.Method;

/**
 * When the original, authorized live API returns liveflag=N, keep the Live tab
 * open and recheck it every 20 seconds. The original callback starts the video
 * only after the server returns liveflag=Y and a usable URL.
 * No direct unauthorized stream access or background activity launch.
 */
public final class LiveWaitHooks {
    private static final Handler MAIN=new Handler(Looper.getMainLooper());
    private static WeakReference<Fragment> ref=new WeakReference<Fragment>(null);
    private static String userKey="";
    private static boolean waiting=false;
    private static View overlay;
    // Polling interval comes from persistent settings.
    private static final Runnable LOOP=new Runnable() {
        @Override public void run() {
            if(!waiting) return;
            Fragment f=ref.get();
            if(f==null || !f.isAdded() || f.getActivity()==null ||
                    f.getActivity().isFinishing()) {
                cancel();return;
            }
            if(!AppSettings.enabled(f.getActivity(),AppSettings.LIVE_WAIT)) {
                cancel();return;
            }
            // Don't surprise users by starting playback while the Live tab
            // isn't visible or a different app is in the foreground.
            if(f.isVisible() && f.getActivity().hasWindowFocus()){
                try {
                    Method method=f.getClass().getDeclaredMethod("getLiveUrl",String.class);
                    method.setAccessible(true);
                    method.invoke(f,userKey);
                }catch(Exception ignored) { }
            }
            if(waiting)MAIN.postDelayed(this,AppSettings.pollMs(f.getActivity()));
        }
    };

    private LiveWaitHooks(){ }

    public static void noteRequest(Object fragment,String key) {
        if(!(fragment instanceof Fragment))return;
        Fragment f=(Fragment)fragment;
        Fragment old=ref.get();
        if(old!=f) {
            cancel();
            ref=new WeakReference<Fragment>(f);
        }
        if(key!=null)userKey=key;
    }

    public static boolean unavailable(Object fragment,Object response) {
        if(!(fragment instanceof Fragment) || response==null) return false;
        try {
            Object flag=response.getClass().getMethod("getLiveflag").invoke(response);
            if(!"N".equals(flag))return false;
        }catch(Exception ex){return false;}
        Fragment f=(Fragment)fragment;
        if(f.getActivity()==null || f.getActivity().isFinishing())return false;
        if(!AppSettings.enabled(f.getActivity(),AppSettings.LIVE_WAIT))return false;
        if(ref.get()!=f)ref=new WeakReference<Fragment>(f);
        if(!waiting){
            waiting=true;
            showOverlay(f.getActivity());
        }
        MAIN.removeCallbacks(LOOP);
        MAIN.postDelayed(LOOP,AppSettings.pollMs(f.getActivity()));
        return true;
    }

    public static void available(Object fragment) {
        if(ref.get()==fragment)cancel();
    }

    public static void cancel() {
        waiting=false;
        MAIN.removeCallbacks(LOOP);
        removeOverlay();
    }

    private static void removeOverlay() {
        if(overlay!=null) {
            ViewGroup parent=(ViewGroup)overlay.getParent();
            if(parent!=null)parent.removeView(overlay);
            overlay=null;
        }
    }

    private static int dp(Activity a,int x) {
        return (int)(x*a.getResources().getDisplayMetrics().density+0.5f);
    }

    private static void showOverlay(final Activity a) {
        removeOverlay();
        View decor=a.getWindow().getDecorView();
        if(!(decor instanceof FrameLayout))return;
        LinearLayout group=new LinearLayout(a);
        group.setOrientation(LinearLayout.HORIZONTAL);
        group.setGravity(Gravity.CENTER_VERTICAL);
        group.setBackground(AppleStyle.rounded(a,0xdc1c1917,14));
        group.setPadding(dp(a,12),dp(a,7),dp(a,12),dp(a,7));
        TextView hint=new TextView(a);
        hint.setText("방송 대기 중 · 시작되면 자동 입장 ("+
                (AppSettings.pollMs(a)/1000)+"초 간격 확인)");
        hint.setTextColor(Color.WHITE);
        hint.setTextSize(12);
        hint.setTypeface(AppleStyle.font(a,false));
        group.addView(hint,new LinearLayout.LayoutParams(0,ViewGroup.LayoutParams.WRAP_CONTENT,1));
        Button stop=new Button(a);
        stop.setAllCaps(false);
        stop.setText("대기 취소");
        stop.setTextSize(11);
        stop.setTypeface(AppleStyle.font(a,true));
        stop.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v){cancel();}
        });
        group.addView(stop);
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM);
        lp.leftMargin=dp(a,8);lp.rightMargin=dp(a,8);lp.bottomMargin=dp(a,30);
        ((FrameLayout)decor).addView(group,lp);
        group.setElevation(dp(a,24));
        overlay=group;
    }
}
