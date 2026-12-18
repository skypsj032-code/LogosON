package com.church.recordmod;

import android.animation.ValueAnimator;
import android.app.Activity;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Shader;
import android.os.Build;
import android.os.SystemClock;
import android.view.View;
import android.view.ViewGroup;
import android.view.animation.DecelerateInterpolator;
import android.widget.FrameLayout;
import java.lang.ref.WeakReference;
import java.lang.reflect.Method;

/** Screen-filling launch background with the existing church logo revealed gently. */
public final class SplashMotion {
    private static final String TAG="logosbox_splash_reveal";
    private SplashMotion(){}

  static void launchAfterSplash(Activity activity){
        Intent next=RequiredSetup.shouldShow(activity)
            ?new Intent(activity,SetupGuideActivity.class)
            :CoverDisplayRouting.homeIntent(activity);
        next.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP);
        activity.startActivity(next);
    }
    /** The original screen already shows {@code intro}. Drawing it again stacks two logos. */
    private static void hideOriginalIntro(Activity activity){
        int id=activity.getResources().getIdentifier("iv_intro","id",activity.getPackageName());
        View original=id==0?null:activity.findViewById(id);
        if(original!=null)original.setVisibility(View.GONE);
    }
    public static void install(Activity activity){
        try{
            hideOriginalIntro(activity);
            boolean dark=AppleStyle.usesDarkMode(activity);
            int background=SplashAppearance.background(dark);
            activity.getWindow().setStatusBarColor(background);
            activity.getWindow().setNavigationBarColor(background);
            activity.getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(background));
            int id=activity.getResources().getIdentifier("intro","drawable",activity.getPackageName());
            if(id==0)return;
            BitmapFactory.Options options=new BitmapFactory.Options();options.inScaled=false;
            Bitmap source=BitmapFactory.decodeResource(activity.getResources(),id,options);
            if(source==null)return;
            ViewGroup root=activity.findViewById(android.R.id.content);
            if(root==null){source.recycle();return;}
            Rect logoBounds=LogoReveal.findLogo(source);
            Bitmap bitmap=dark?clearDarkBackdrop(source):lightLogo(source);
            if(bitmap!=source&&!source.isRecycled())source.recycle();
            View decor=activity.getWindow().getDecorView();
            if(Build.VERSION.SDK_INT>=30){
                android.view.WindowInsetsController ic=decor.getWindowInsetsController();
                if(ic!=null){
                    int mask=android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS|
                        android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    ic.setSystemBarsAppearance(dark?0:mask,mask);
                }
            }else{
                int flags=decor.getSystemUiVisibility();
                if(Build.VERSION.SDK_INT>=23){
                    if(dark)flags&=~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                    else flags|=View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                }
                if(Build.VERSION.SDK_INT>=26){
                    if(dark)flags&=~View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                    else flags|=View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                }
                decor.setSystemUiVisibility(flags);
            }
            LogoReveal logo=new LogoReveal(activity,bitmap,logoBounds,background);
            logo.setTag(TAG);logo.setContentDescription("연세중앙교회 시작 화면");
            root.addView(logo,new ViewGroup.LayoutParams(-1,-1));
        }catch(Exception ignored){/* keep the original launch screen as fallback */}
    }
    private static Bitmap clearDarkBackdrop(Bitmap original){
        int width=original.getWidth(),height=original.getHeight();
        Bitmap output=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
        int[] row=new int[width];
        for(int y=0;y<height;y++){
            original.getPixels(row,0,width,0,y,width,1);
            for(int x=0;x<width;x++){
                int p=row[x];
                int r=(p>>>16)&255,g=(p>>>8)&255,b=p&255;
                if(Math.max(r,Math.max(g,b))<42)row[x]=0;
            }
            output.setPixels(row,0,width,0,y,width,1);
        }
        return output;
    }
    private static Bitmap lightLogo(Bitmap original){
        int width=original.getWidth(),height=original.getHeight();
        Bitmap output=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
        int[] row=new int[width];
        for(int y=0;y<height;y++){
            original.getPixels(row,0,width,0,y,width,1);
            for(int x=0;x<width;x++)row[x]=SplashAppearance.lightPixel(row[x]);
            output.setPixels(row,0,width,0,y,width,1);
        }
        return output;
    }
    /** Defer only an already-ready home transition until the short reveal ends. */
    public static boolean deferHome(Activity activity){
        ViewGroup root=activity.findViewById(android.R.id.content);
        View found=root==null?null:root.findViewWithTag(TAG);
        if(!(found instanceof LogoReveal))return false;
        return ((LogoReveal)found).deferHome(activity);
    }
    private static final class LogoReveal extends View {
        private static final int REVEAL_MS=1400;
        private final Bitmap bitmap;
        private final Rect bounds;
        private final Paint imagePaint=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG);
        private final Paint mask=new Paint(Paint.ANTI_ALIAS_FLAG);
        private long minEnd;
        private final long firstFrameDeadline;
        private ValueAnimator animator;
        private float reveal=1f;
        private boolean posted,animationStarted,animationScheduled,progressLogged;
        LogoReveal(Activity activity,Bitmap source,Rect logoBounds,int background){
            super(activity);bitmap=source;setBackgroundColor(background);
            bounds=logoBounds;
            boolean animate=Build.VERSION.SDK_INT<26||ValueAnimator.areAnimatorsEnabled();
            minEnd=SystemClock.elapsedRealtime()+(animate?REVEAL_MS:0);
            firstFrameDeadline=SystemClock.elapsedRealtime()+5000;
            if(animate){
                reveal=0.75f;
                animator=ValueAnimator.ofFloat(0.75f,0.75f,1f);
                animator.setDuration(REVEAL_MS);
                animator.setInterpolator(new android.view.animation.LinearInterpolator());
                animator.addUpdateListener(a->{
                    reveal=(Float)a.getAnimatedValue();
                    if(!progressLogged&&reveal>.03f&&reveal<.96f){
                        progressLogged=true;
                        android.util.Log.i("LogosboxSplash","SPLASH_REVEAL_PROGRESS");
                    }
                    invalidate();
                });
            }
        }
        private static Rect findLogo(Bitmap b){
            int w=b.getWidth(),h=b.getHeight(),left=w,top=h,right=-1,bottom=-1;
            int[] row=new int[w];
            for(int y=0;y<h;y++){
                b.getPixels(row,0,w,0,y,w,1);
                for(int x=0;x<w;x++){
                    int p=row[x];
                    if(Color.alpha(p)>16&&Math.max(Color.red(p),Math.max(Color.green(p),Color.blue(p)))>38){
                        left=Math.min(left,x);right=Math.max(right,x);
                        top=Math.min(top,y);bottom=Math.max(bottom,y);
                    }
                }
            }
            return right<left?new Rect(0,0,w,h):new Rect(left,top,right+1,bottom+1);
        }
        @Override public void onWindowFocusChanged(boolean focused){
            super.onWindowFocusChanged(focused);
            if(focused)startRevealWhenVisible();
        }
        private void startRevealWhenVisible(){
            if(animator==null||animationStarted||animationScheduled||
               !isShown()||!hasWindowFocus())return;
            animationScheduled=true;
            // A launch window can draw before it is visible to the user.
            // Allow its first focused frame to reach the display before the
            // reveal timer starts, including on slower Android devices.
            postOnAnimation(()->postDelayed(()->{
                animationScheduled=false;
                if(animator==null||animationStarted||!isAttachedToWindow()||
                   !isShown()||!hasWindowFocus())return;
                animationStarted=true;
                minEnd=SystemClock.elapsedRealtime()+REVEAL_MS;
                animator.start();
            },120));
        }
        @Override protected void onDraw(Canvas canvas){
            super.onDraw(canvas);
            startRevealWhenVisible();
            float density=getResources().getDisplayMetrics().density;
            float sidePad=32*density;
            float maxW=Math.max(1f,getWidth()-sidePad*2);
            float maxH=Math.max(1f,getHeight()*.24f);
            float scale=Math.min(maxW/bounds.width(),maxH/bounds.height());
            float width=bounds.width()*scale;
            float height=bounds.height()*scale;
            float x=(getWidth()-width)/2f;
            float y=(getHeight()-height)/2f;
            RectF target=new RectF(x,y,x+width,y+height);
            imagePaint.setAlpha((int)(255*Math.min(1f,reveal)));
            canvas.drawBitmap(bitmap,bounds,target,imagePaint);
        }
        boolean deferHome(Activity activity){
            long now=SystemClock.elapsedRealtime();
            long wait=Math.max(0,minEnd-now);
            if(animator!=null&&!animationStarted&&now<firstFrameDeadline)
                wait=Math.max(wait,150);
            if(wait==0)return false;
            if(!posted){
                posted=true;WeakReference<Activity> ref=new WeakReference<>(activity);
                postDelayed(()->{
                    posted=false;
                    Activity a=ref.get();
                    if(a==null||a.isFinishing()||(Build.VERSION.SDK_INT>=17&&a.isDestroyed()))return;
                    if(MobileHomeActivity.hasActiveHome()){a.finish();return;}
                    // A first draw can reset minEnd after this callback was
                    // scheduled; recheck before leaving the reveal.
                    if(deferHome(a))return;
                    try{
                        launchAfterSplash(a);
                        a.overridePendingTransition(android.R.anim.fade_in,android.R.anim.fade_out);
                        a.finish();
                    }catch(Exception error){
                        // Fall back to the existing launcher dispatch instead
                        // of trapping the user on a failed reveal transition.
                        try{Method method=a.getClass().getDeclaredMethod("goMainActivity");
                            method.setAccessible(true);method.invoke(a);}
                        catch(Exception again){AppLog.e("LogosboxSplash","Home launch failed",again);}
                    }
                },wait+20);
            }
            return true;
        }
        @Override protected void onDetachedFromWindow(){
            if(animator!=null)animator.cancel();
            super.onDetachedFromWindow();
        }
    }
}

