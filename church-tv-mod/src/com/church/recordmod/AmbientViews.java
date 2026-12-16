package com.church.recordmod;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.os.SystemClock;
import android.view.View;
import android.view.animation.LinearInterpolator;

/** Small drawn pieces of the A ambient player (decorative ones are hidden from accessibility). */
final class AmbientViews {
    private AmbientViews(){}

    /** Live/recording dot: outer ring breathes 1600ms (scale 1→1.6, alpha .4→0); fixed when animations are off. */
    static final class BreathingDot extends View {
        private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        private int color;
        private float phase;
        private ValueAnimator animator;
        BreathingDot(Context c,int color){
            super(c);
            this.color=color;
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        }
        void setColor(int value){color=value;invalidate();}
        @Override protected void onAttachedToWindow(){
            super.onAttachedToWindow();
            if(AppleStyle.animationsOff(getContext()))return;
            animator=ValueAnimator.ofFloat(0f,1f);
            animator.setDuration(1600);
            animator.setRepeatCount(ValueAnimator.INFINITE);
            animator.setInterpolator(new android.view.animation.AccelerateDecelerateInterpolator());
            animator.addUpdateListener(a->{phase=(float)a.getAnimatedValue();invalidate();});
            animator.start();
        }
        @Override protected void onDetachedFromWindow(){
            if(animator!=null)animator.cancel();
            animator=null;
            super.onDetachedFromWindow();
        }
        @Override protected void onDraw(Canvas canvas){
            float cx=getWidth()/2f,cy=getHeight()/2f;
            float r=Math.min(cx,cy)/1.6f;
            if(animator!=null){
                paint.setColor(color);
                paint.setAlpha((int)(102*(1f-phase)));
                canvas.drawCircle(cx,cy,r*(1f+.6f*phase),paint);
            }
            paint.setColor(color);
            canvas.drawCircle(cx,cy,r,paint);
        }
    }

    /** 10s countdown ring over the next-video thumbnail; linear sweep, number pulses each second. */
    static final class CountdownRing extends View {
        private final Paint track=new Paint(Paint.ANTI_ALIAS_FLAG),arc=new Paint(Paint.ANTI_ALIAS_FLAG),
            text=new Paint(Paint.ANTI_ALIAS_FLAG),fill=new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF oval=new RectF();
        private long deadline,total;
        private int shown=-1;
        CountdownRing(Context c){
            super(c);
            float density=c.getResources().getDisplayMetrics().density;
            track.setStyle(Paint.Style.STROKE);track.setStrokeWidth(3*density);track.setColor(0x55ffffff);
            arc.setStyle(Paint.Style.STROKE);arc.setStrokeWidth(3*density);arc.setStrokeCap(Paint.Cap.ROUND);
            arc.setColor(0xffffffff);
            fill.setColor(0x85100c12);
            text.setColor(0xffffffff);text.setTextAlign(Paint.Align.CENTER);
            text.setTypeface(Typeface.DEFAULT_BOLD);text.setTextSize(15*c.getResources().getDisplayMetrics().scaledDensity);
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        }
        void start(long deadlineElapsed,long totalMs){deadline=deadlineElapsed;total=Math.max(1,totalMs);shown=-1;invalidate();}
        void stop(){deadline=0;invalidate();}
        @Override protected void onDraw(Canvas canvas){
            if(deadline==0)return;
            long left=Math.max(0,deadline-SystemClock.elapsedRealtime());
            float stroke=arc.getStrokeWidth();
            float size=Math.min(getWidth(),getHeight())-stroke*2;
            float cx=getWidth()/2f,cy=getHeight()/2f;
            oval.set(cx-size/2,cy-size/2,cx+size/2,cy+size/2);
            canvas.drawCircle(cx,cy,size/2,fill);
            canvas.drawOval(oval,track);
            canvas.drawArc(oval,-90,360f*left/total,false,arc);
            int seconds=(int)((left+999)/1000);
            if(seconds!=shown){
                shown=seconds;
                if(!AppleStyle.animationsOff(getContext()))
                    animate().scaleX(.9f).scaleY(.9f).setDuration(60).withEndAction(()->
                        animate().scaleX(1f).scaleY(1f).setDuration(60).start()).start();
            }
            Paint.FontMetrics m=text.getFontMetrics();
            canvas.drawText(String.valueOf(seconds),cx,cy-(m.ascent+m.descent)/2,text);
            if(left>0)postInvalidateOnAnimation();
        }
    }

    /** Recording progress ring with a breathing-free center dot (the chip dot breathes). */
    static final class ProgressRing extends View {
        private final Paint track=new Paint(Paint.ANTI_ALIAS_FLAG),arc=new Paint(Paint.ANTI_ALIAS_FLAG),
            dot=new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF oval=new RectF();
        private float fraction;
        ProgressRing(Context c){
            super(c);
            float density=c.getResources().getDisplayMetrics().density;
            track.setStyle(Paint.Style.STROKE);track.setStrokeWidth(4*density);
            arc.setStyle(Paint.Style.STROKE);arc.setStrokeWidth(4*density);arc.setStrokeCap(Paint.Cap.ROUND);
            arc.setColor(AppleStyle.RECORD_RED);
            dot.setColor(AppleStyle.RECORD_RED);
            track.setColor(AppleStyle.subtleFill()|0x22000000);
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        }
        /** fraction<0 means no automatic stop: a full ring. */
        void setFraction(float value){fraction=value;invalidate();}
        @Override protected void onDraw(Canvas canvas){
            float stroke=arc.getStrokeWidth();
            float size=Math.min(getWidth(),getHeight())-stroke*2;
            float cx=getWidth()/2f,cy=getHeight()/2f;
            oval.set(cx-size/2,cy-size/2,cx+size/2,cy+size/2);
            canvas.drawOval(oval,track);
            canvas.drawArc(oval,-90,fraction<0?360f:360f*Math.min(1f,fraction),false,arc);
            canvas.drawCircle(cx,cy,size*.22f,dot);
        }
    }

    /** Decorative sound bars for listening mode (hidden from accessibility). */
    static final class WaveBars extends View {
        private static final float[] HEIGHTS={.35f,.6f,.9f,.55f,.75f,1f,.45f,.8f,.6f,.95f,.5f,.7f,.4f,.85f,.55f,.3f};
        private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF bar=new RectF();
        private final int count;
        private ValueAnimator animator;
        private float phase;
        WaveBars(Context c,int color,int count){
            super(c);
            this.count=count;
            paint.setColor(color);
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        }
        void setColor(int color){paint.setColor(color);invalidate();}
        void setPlaying(boolean playing){
            if(playing&&animator==null&&!AppleStyle.animationsOff(getContext())&&isAttachedToWindow()){
                animator=ValueAnimator.ofFloat(0f,(float)(Math.PI*2));
                animator.setDuration(2400);
                animator.setRepeatCount(ValueAnimator.INFINITE);
                animator.setInterpolator(new LinearInterpolator());
                animator.addUpdateListener(a->{phase=(float)a.getAnimatedValue();invalidate();});
                animator.start();
            }else if(!playing&&animator!=null){animator.cancel();animator=null;phase=0;invalidate();}
        }
        @Override protected void onDetachedFromWindow(){
            if(animator!=null)animator.cancel();
            animator=null;
            super.onDetachedFromWindow();
        }
        @Override protected void onDraw(Canvas canvas){
            float w=getWidth(),h=getHeight();
            float slot=w/count,bw=Math.max(2f,slot*.45f);
            for(int i=0;i<count;i++){
                float base=HEIGHTS[i%HEIGHTS.length];
                float k=animator==null?base:Math.max(.2f,base*(.65f+.35f*(float)Math.sin(phase+i*.7f)));
                float bh=Math.max(bw,h*k);
                float x=i*slot+(slot-bw)/2;
                bar.set(x,(h-bh)/2,x+bw,(h+bh)/2);
                canvas.drawRoundRect(bar,bw/2,bw/2,paint);
            }
        }
    }
}
