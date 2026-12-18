package com.church.recordmod;

import android.app.Activity;
import android.app.Application;
import android.content.Intent;
import android.graphics.PixelFormat;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.view.ActionMode;
import android.view.KeyEvent;
import android.view.Menu;
import android.view.MenuItem;
import android.view.MotionEvent;
import android.view.SearchEvent;
import android.view.VelocityTracker;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;
import android.view.animation.DecelerateInterpolator;
import android.view.animation.PathInterpolator;
import android.widget.AbsSeekBar;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;

import java.lang.ref.WeakReference;
import java.util.ArrayList;

/**
 * One navigation motion contract for all Logosbox screens (iOS-like, 2026-12).
 * - Push/pop: res/anim logos_activity_* (350ms, logos_ios curve; previous screen
 *   parallax -30% with ~10% dim).
 * - Bottom tabs and home content: 150ms fade, no sideways slide.
 * - Left-edge swipe back follows the finger and runs the screen's own onBackPressed().
 * Playback drags keep PlaybackDragMotion; MiniVideoHandoff and splash keep their own motion.
 */
public final class LogosMotion {
    private LogosMotion(){}
    static final int PUSH_MS=350,FADE_MS=150;
    /** Same fast-then-soft curve as res/interpolator/logos_ios.xml. */
    static PathInterpolator ios(){return new PathInterpolator(.32f,.72f,0f,1f);}
    public static void start(Activity activity,Intent intent){
        start(activity,intent,true);
    }
    static void start(Activity activity,Intent intent,boolean animate){
        if(activity instanceof MobileHomeActivity && intent.getComponent()!=null&&
            activity.getPackageName().equals(intent.getComponent().getPackageName()))
            ((MobileHomeActivity)activity).prepareInternalNavigation();
        android.util.Log.i("LogosboxMotion",(animate?"ACTIVITY_PUSH ":"ACTIVITY_INSTANT ")+activity.getClass().getSimpleName()+
            " -> "+(intent.getComponent()==null?"external":intent.getComponent().getShortClassName()));
        activity.startActivity(intent);
        if(animate)forward(activity);
        else activity.overridePendingTransition(0,0);
    }
    /** Bottom tab between screens: short fade only. */
    static void startTab(Activity activity,Intent intent){
        start(activity,intent,false);
        tabFade(activity);
    }
    static void tabFade(Activity activity){
        if(activity==null)return;
        int in=anim(activity,"logos_fade_in"),out=anim(activity,"logos_fade_out");
        if(in!=0&&out!=0)activity.overridePendingTransition(in,out);
        else activity.overridePendingTransition(android.R.anim.fade_in,android.R.anim.fade_out);
    }
    /** Same-level swap (fold/unfold cover routing): fade instead of a push. */
    static void swap(Activity activity,Intent intent){
        android.util.Log.i("LogosboxMotion","ACTIVITY_SWAP "+activity.getClass().getSimpleName());
        activity.startActivity(intent);
        tabFade(activity);
    }
    private static int anim(Activity activity,String name){
        return activity.getResources().getIdentifier(name,"anim",activity.getPackageName());
    }
    private static void slide(Activity activity,int enter,int exit){
        if(enter!=0&&exit!=0)
            activity.overridePendingTransition(enter,exit);
        else{
            activity.overridePendingTransition(android.R.anim.fade_in,android.R.anim.fade_out);
        }
    }
    public static void forward(Activity activity){
        if(activity==null)return;
        slide(activity,
            anim(activity,"logos_activity_open_enter"),
            anim(activity,"logos_activity_open_exit"));
    }
    public static void back(Activity activity){
        if(activity==null)return;
        if(EdgeSwipe.finishing==activity){activity.overridePendingTransition(0,0);return;}
        slide(activity,
            anim(activity,"logos_activity_close_enter"),
            anim(activity,"logos_activity_close_exit"));
    }
    /** Home content switch: new content fades in over the old one (150ms). */
    static void crossFade(View incoming,View outgoing,Runnable removeOutgoing){
        // The old content stays opaque underneath so the page never dips to blank mid-fade.
        if(outgoing!=null){outgoing.animate().cancel();outgoing.setTranslationX(0f);outgoing.setAlpha(1f);}
        if(incoming==null){if(removeOutgoing!=null)removeOutgoing.run();return;}
        incoming.animate().cancel();
        incoming.setTranslationX(0f);
        incoming.setAlpha(0f);
        incoming.animate().alpha(1f).setDuration(FADE_MS)
            .setInterpolator(new DecelerateInterpolator())
            .withEndAction(removeOutgoing).start();
    }
    public static void reveal(View view){
        if(view==null)return;
        view.animate().cancel();
        // Keep content visible when live/network results arrive; zero alpha
        // caused a fully blank page during otherwise normal navigation.
        view.setAlpha(1f);
        view.setTranslationY(8f*view.getResources().getDisplayMetrics().density);
        view.animate().translationY(0f)
            .setInterpolator(new DecelerateInterpolator(1.3f))
            .setDuration(220)
            .start();
    }

    // ---- activity order, for the screen revealed under an edge swipe ----
    private static final ArrayList<WeakReference<Activity>> STACK=new ArrayList<>();
    private static boolean tracking;
    private static void track(Activity activity){
        if(!tracking){
            tracking=true;
            activity.getApplication().registerActivityLifecycleCallbacks(new Application.ActivityLifecycleCallbacks(){
                @Override public void onActivityCreated(Activity a,Bundle b){remember(a);}
                @Override public void onActivityStarted(Activity a){}
                @Override public void onActivityResumed(Activity a){}
                @Override public void onActivityPaused(Activity a){}
                @Override public void onActivityStopped(Activity a){}
                @Override public void onActivitySaveInstanceState(Activity a,Bundle b){}
                @Override public void onActivityDestroyed(Activity a){forget(a);}
            });
        }
        remember(activity);
    }
    private static void remember(Activity a){
        for(WeakReference<Activity> r:STACK)if(r.get()==a)return;
        STACK.add(new WeakReference<>(a));
    }
    private static void forget(Activity a){
        Window window=a.getWindow();
        if(window!=null&&window.getCallback() instanceof EdgeSwipe)
            ((EdgeSwipe)window.getCallback()).cleanup();
        for(int i=STACK.size()-1;i>=0;i--){Activity x=STACK.get(i).get();if(x==null||x==a)STACK.remove(i);}
    }
    static Activity below(Activity top){
        Activity found=null;
        for(WeakReference<Activity> r:STACK){
            Activity a=r.get();
            if(a==top)return found;
            if(a!=null&&!a.isFinishing()&&a.getTaskId()==top.getTaskId())found=a;
        }
        return null;
    }

    /**
     * Install the left-edge swipe back. Not on the task root (nothing to reveal), the
     * playback screen (PlaybackDragMotion, fullscreen, seek bars) or the audio editor
     * (horizontal waveform drag). Touches inside the system gesture inset stay with
     * Android's back gesture; the swipe zone starts just inside it.
     */
    static void install(Activity activity){
        if(activity==null)return;
        track(activity);
        if(activity instanceof MobilePlayerActivity||activity instanceof AudioEditorActivity||
           activity instanceof CoverNowPlayingActivity||activity instanceof MobileHomeActivity)return;
        Window window=activity.getWindow();
        Window.Callback current=window.getCallback();
        if(current==null||current instanceof EdgeSwipe)return;
        // A translucent surface lets the screen underneath show through while dragging.
        window.setFormat(PixelFormat.TRANSLUCENT);
        window.setCallback(new EdgeSwipe(activity,current));
    }

    static final class EdgeSwipe implements Window.Callback {
        static Activity finishing;
        private final Activity activity;
        private final Window.Callback base;
        private final float density;
        private final int slop;
        private boolean armed,dragging,settling;
        private float downX,downY,dx;
        private VelocityTracker velocity;
        private android.animation.ValueAnimator activeAnimator;
        private Activity under;
        private Drawable underForeground;
        private ColorDrawable dim;
        private GradientDrawable shadow;
        EdgeSwipe(Activity activity,Window.Callback base){
            this.activity=activity;this.base=base;
            density=activity.getResources().getDisplayMetrics().density;
            slop=ViewConfiguration.get(activity).getScaledTouchSlop();
        }
        private void releaseVelocity(){
            if(velocity!=null){velocity.recycle();velocity=null;}
        }
        private View decor(){return activity.getWindow().getDecorView();}
        private int edgeZone(){
            int inset=0;
            if(Build.VERSION.SDK_INT>=29&&decor().getRootWindowInsets()!=null)
                inset=decor().getRootWindowInsets().getSystemGestureInsets().left;
            return inset+(int)(24*density);
        }
        @Override public boolean dispatchTouchEvent(MotionEvent ev){
            if(settling)return true;
            int action=ev.getActionMasked();
            if(action==MotionEvent.ACTION_DOWN){
                armed=!activity.isTaskRoot()&&decor().getLayoutDirection()!=View.LAYOUT_DIRECTION_RTL&&
                    ev.getRawX()<=edgeZone()&&!conflicts(decor(),ev.getRawX(),ev.getRawY());
                dragging=false;downX=ev.getRawX();downY=ev.getRawY();
                if(armed){releaseVelocity();velocity=VelocityTracker.obtain();velocity.addMovement(ev);}
                return base.dispatchTouchEvent(ev);
            }
            if(!armed)return base.dispatchTouchEvent(ev);
            if(velocity!=null)velocity.addMovement(ev);
            float moveX=ev.getRawX()-downX,moveY=ev.getRawY()-downY;
            if(!dragging){
                if(action==MotionEvent.ACTION_MOVE){
                    if(moveX>slop&&moveX>Math.abs(moveY)*2){
                        dragging=true;
                        MotionEvent cancel=MotionEvent.obtain(ev);
                        cancel.setAction(MotionEvent.ACTION_CANCEL);
                        base.dispatchTouchEvent(cancel);
                        cancel.recycle();
                        begin();
                    }else if(Math.abs(moveY)>slop||moveX<-slop){armed=false;releaseVelocity();}
                }else if(action==MotionEvent.ACTION_UP||action==MotionEvent.ACTION_CANCEL){armed=false;releaseVelocity();}
                if(!dragging)return base.dispatchTouchEvent(ev);
            }
            if(action==MotionEvent.ACTION_MOVE){move(Math.max(0f,moveX));return true;}
            if(action==MotionEvent.ACTION_UP||action==MotionEvent.ACTION_CANCEL){
                float vx=0;
                if(velocity!=null){velocity.computeCurrentVelocity(1000);vx=velocity.getXVelocity();releaseVelocity();}
                armed=false;dragging=false;
                int width=decor().getWidth();
                boolean complete=action==MotionEvent.ACTION_UP&&
                    (dx>width*.35f||(vx>800*density&&dx>16*density));
                if(complete)complete();else settle(0f,null);
                return true;
            }
            return true;
        }
        /** Horizontal scrollers and seek bars under the finger keep their own drag. */
        private static boolean conflicts(View root,float x,float y){
            View hit=root;
            while(hit instanceof ViewGroup){
                ViewGroup group=(ViewGroup)hit;
                View next=null;
                int[] at=new int[2];
                for(int i=group.getChildCount()-1;i>=0;i--){
                    View child=group.getChildAt(i);
                    if(child.getVisibility()!=View.VISIBLE)continue;
                    child.getLocationOnScreen(at);
                    if(x>=at[0]&&x<at[0]+child.getWidth()&&y>=at[1]&&y<at[1]+child.getHeight()){next=child;break;}
                }
                if(next==null)break;
                if(next instanceof AbsSeekBar||next instanceof HorizontalScrollView||
                   next.canScrollHorizontally(-1))return true;
                hit=next;
            }
            return false;
        }
        private void begin(){
            translucent(true);
            under=below(activity);
            if(under!=null){
                View u=under.getWindow().getDecorView();
                if(u instanceof FrameLayout){
                    underForeground=((FrameLayout)u).getForeground();
                    dim=new ColorDrawable(0xff000000);
                    ((FrameLayout)u).setForeground(dim);
                }
                shadow=new GradientDrawable(GradientDrawable.Orientation.LEFT_RIGHT,new int[]{0x00000000,0x22000000});
                u.getOverlay().add(shadow);
            }
            android.util.Log.i("LogosboxMotion","EDGE_SWIPE_BEGIN "+activity.getClass().getSimpleName()+
                " under="+(under==null?"none":under.getClass().getSimpleName()));
            move(0f);
        }
        private void move(float x){
            dx=x;
            View d=decor();
            int width=Math.max(1,d.getWidth());
            d.setTranslationX(x);
            float p=Math.min(1f,x/width);
            if(under!=null){
                View u=under.getWindow().getDecorView();
                float shift=-.3f*width*(1f-p);
                u.setTranslationX(shift);
                if(dim!=null)dim.setAlpha((int)(255*.10f*(1f-p)));
                if(shadow!=null){
                    int edge=(int)(x-shift);
                    shadow.setBounds(edge-(int)(14*density),0,edge,u.getHeight());
                }
            }
        }
        private void settle(float target,Runnable end){
            settling=true;
            final float from=dx;
            int width=Math.max(1,decor().getWidth());
            long ms=(long)Math.max(120,PUSH_MS*Math.abs(target-from)/width);
            if(activeAnimator!=null){activeAnimator.cancel();activeAnimator=null;}
            android.animation.ValueAnimator a=android.animation.ValueAnimator.ofFloat(from,target);
            activeAnimator=a;
            a.setDuration(ms);
            a.setInterpolator(ios());
            a.addUpdateListener(v->move((float)v.getAnimatedValue()));
            a.addListener(new android.animation.AnimatorListenerAdapter(){
                @Override public void onAnimationEnd(android.animation.Animator animation){
                    if(activeAnimator==a)activeAnimator=null;
                    settling=false;
                    if(end!=null)end.run();
                    else{restoreUnder();translucent(false);
                        android.util.Log.i("LogosboxMotion","EDGE_SWIPE_CANCEL "+activity.getClass().getSimpleName());}
                }
            });
            a.start();
        }
        private void complete(){
            settle(decor().getWidth(),()->{
                android.util.Log.i("LogosboxMotion","EDGE_SWIPE_BACK "+activity.getClass().getSimpleName());
                finishing=activity;
                try{activity.onBackPressed();}
                finally{finishing=null;}
                if(activity.isFinishing()){
                    activity.overridePendingTransition(0,0);
                    restoreUnder();
                }else{
                    // The screen asked something first (e.g. a confirm dialog): slide back in place.
                    settle(0f,null);
                }
            });
        }
        void cleanup(){
            settling=false;armed=false;dragging=false;
            if(activeAnimator!=null){activeAnimator.cancel();activeAnimator=null;}
            releaseVelocity();
            restoreUnder();
        }
        private void restoreUnder(){
            if(under!=null){
                View u=under.getWindow().getDecorView();
                u.setTranslationX(0f);
                if(u instanceof FrameLayout&&dim!=null)((FrameLayout)u).setForeground(underForeground);
                if(shadow!=null)u.getOverlay().remove(shadow);
            }
            under=null;dim=null;shadow=null;underForeground=null;
        }
        private void translucent(boolean on){
            try{
                if(Build.VERSION.SDK_INT>=30){activity.setTranslucent(on);return;}
                if(on){
                    Class<?> listener=Class.forName("android.app.Activity$TranslucentConversionListener");
                    java.lang.reflect.Method m=Activity.class.getDeclaredMethod("convertToTranslucent",
                        listener,android.app.ActivityOptions.class);
                    m.setAccessible(true);
                    m.invoke(activity,null,null);
                }else{
                    java.lang.reflect.Method m=Activity.class.getDeclaredMethod("convertFromTranslucent");
                    m.setAccessible(true);
                    m.invoke(activity);
                }
            }catch(Throwable unavailable){
                android.util.Log.w("LogosboxMotion","EDGE_SWIPE translucent="+on+" unavailable: "+unavailable);
            }
        }
        // ---- everything else goes to the activity unchanged ----
        @Override public boolean dispatchKeyEvent(KeyEvent e){return base.dispatchKeyEvent(e);}
        @Override public boolean dispatchKeyShortcutEvent(KeyEvent e){return base.dispatchKeyShortcutEvent(e);}
        @Override public boolean dispatchTrackballEvent(MotionEvent e){return base.dispatchTrackballEvent(e);}
        @Override public boolean dispatchGenericMotionEvent(MotionEvent e){return base.dispatchGenericMotionEvent(e);}
        @Override public boolean dispatchPopulateAccessibilityEvent(AccessibilityEvent e){return base.dispatchPopulateAccessibilityEvent(e);}
        @Override public View onCreatePanelView(int f){return base.onCreatePanelView(f);}
        @Override public boolean onCreatePanelMenu(int f,Menu m){return base.onCreatePanelMenu(f,m);}
        @Override public boolean onPreparePanel(int f,View v,Menu m){return base.onPreparePanel(f,v,m);}
        @Override public boolean onMenuOpened(int f,Menu m){return base.onMenuOpened(f,m);}
        @Override public boolean onMenuItemSelected(int f,MenuItem i){return base.onMenuItemSelected(f,i);}
        @Override public void onWindowAttributesChanged(WindowManager.LayoutParams a){base.onWindowAttributesChanged(a);}
        @Override public void onContentChanged(){base.onContentChanged();}
        @Override public void onWindowFocusChanged(boolean f){base.onWindowFocusChanged(f);}
        @Override public void onAttachedToWindow(){base.onAttachedToWindow();}
        @Override public void onDetachedFromWindow(){base.onDetachedFromWindow();}
        @Override public void onPanelClosed(int f,Menu m){base.onPanelClosed(f,m);}
        @Override public boolean onSearchRequested(){return base.onSearchRequested();}
        @Override public boolean onSearchRequested(SearchEvent e){return base.onSearchRequested(e);}
        @Override public ActionMode onWindowStartingActionMode(ActionMode.Callback c){return base.onWindowStartingActionMode(c);}
        @Override public ActionMode onWindowStartingActionMode(ActionMode.Callback c,int t){return base.onWindowStartingActionMode(c,t);}
        @Override public void onActionModeStarted(ActionMode m){base.onActionModeStarted(m);}
        @Override public void onActionModeFinished(ActionMode m){base.onActionModeFinished(m);}
        @Override public void onProvideKeyboardShortcuts(java.util.List<android.view.KeyboardShortcutGroup> d,Menu m,int id){base.onProvideKeyboardShortcuts(d,m,id);}
        @Override public void onPointerCaptureChanged(boolean c){base.onPointerCaptureChanged(c);}
    }
}
