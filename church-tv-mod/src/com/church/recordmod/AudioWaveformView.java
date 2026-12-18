package com.church.recordmod;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;

/**
 * Seekable waveform with independent trim handles, pinch zoom and horizontal pan.
 * Display is derived from decoded PCM peaks, not a decorative/random graphic.
 */
public final class AudioWaveformView extends View {
    public interface OnSelectionChanged { void changed(long startMs, long endMs); }
    public interface OnSelectionCommit { void committed(long startMs,long endMs); }

    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final ScaleGestureDetector scaler;
    private float[] peaks=new float[0];
    private int totalPeaks=0;
    private long durationMs=1;
    private long startMs=0;
    private long endMs=1;
    private double viewportMs=1;
    private double offsetMs=0;
    private float lastX;
    private float downX;
    private boolean moved;
    private int drag=0; // 1 start, 2 end, 3 pan, 4 pending tap
    private boolean zooming;
    private boolean multiTouched;
    private long gestureStart,gestureEnd,playheadMs=-1;
    private OnSelectionChanged listener;
    private OnSelectionCommit commitListener;
    private final int red=AppleStyle.ACCENT;
    private final int muted=AppleStyle.SECONDARY;

    public AudioWaveformView(Context context){
        super(context);
        setLayerType(View.LAYER_TYPE_SOFTWARE,null);
        scaler=new ScaleGestureDetector(context,new ScaleGestureDetector.SimpleOnScaleGestureListener(){
            @Override public boolean onScale(ScaleGestureDetector d){
                if(durationMs<=0)return false;
                double old=viewportMs;
                double v=Math.max(250,Math.min(durationMs,old/Math.max(.2,Math.min(5.0,d.getScaleFactor()))));
                double focus=d.getFocusX()/Math.max(1,getWidth());
                offsetMs=clampOffset(offsetMs+old*focus-v*focus,v);
                viewportMs=v;
                invalidate();
                return true;
            }
            @Override public boolean onScaleBegin(ScaleGestureDetector d){
                zooming=true;return true;
            }
            @Override public void onScaleEnd(ScaleGestureDetector d){zooming=false;}
        });
        setBackgroundColor(AppleStyle.SURFACE);
    }
    private float dp(float n){return n*getResources().getDisplayMetrics().density;}
    private double clampOffset(double x,double view){
        return Math.max(0,Math.min(Math.max(0,durationMs-view),x));
    }
    public void setOnSelectionChanged(OnSelectionChanged l){listener=l;}
    public void setOnSelectionCommit(OnSelectionCommit l){commitListener=l;}
    public void setPlayhead(long ms){playheadMs=ms;invalidate();}
    public void setWaveform(float[] wave,long duration){
        peaks=wave==null?new float[0]:wave;
        totalPeaks=peaks.length;
        durationMs=Math.max(1,duration);
        playheadMs=-1;
        startMs=0;endMs=durationMs;
        viewportMs=durationMs;offsetMs=0;
        setContentDescription(peaks.length==0?"파형 준비 중":"파형 데이터 분석 완료");
        invalidate();notifySelection();
    }
    /** Refresh decoded data without moving the user's selection or viewport. */
    public void updateWaveform(float[] decoded,int expectedPeaks,int percent,boolean hasSignal){
        peaks=decoded==null?new float[0]:decoded;
        totalPeaks=Math.max(peaks.length,expectedPeaks);
        if(peaks.length>0)setContentDescription(percent>=100?
            "파형 데이터 분석 완료 · "+(hasSignal?"소리 감지":"무음"):
            "파형 데이터 분석 중 "+percent+"% · "+(hasSignal?"소리 감지":"무음"));
        invalidate();
    }
    /** Long recordings open on the beginning so early real peaks are visible. */
    public void showBeginning(){
        if(durationMs>120000){
            viewportMs=Math.min(durationMs,60000);
            offsetMs=0;
            invalidate();
        }
    }
    public long startMs(){return startMs;}
    public long endMs(){return endMs;}
    public void setSelection(long start,long end){
        long s=Math.max(0,Math.min(durationMs-1,start));
        long e=Math.max(s+1,Math.min(durationMs,end));
        startMs=s;endMs=e;
        invalidate();notifySelection();
    }
    public void zoom(float factor){
        double center=(startMs+endMs)*.5;
        double old=viewportMs;
        double next=Math.max(250,Math.min(durationMs,old*factor));
        if(Math.abs(next-old)<.001)return;
        offsetMs=clampOffset(center-next/2,next);
        viewportMs=next;invalidate();
    }
    public void showAll(){viewportMs=durationMs;offsetMs=0;invalidate();}
    public void focusOnSelection(){
        viewportMs=Math.max(250,Math.min(durationMs,Math.max(1200,(endMs-startMs)*1.4)));
        offsetMs=clampOffset(((double)startMs+endMs)*.5-viewportMs/2,viewportMs);
        invalidate();
    }
    private void notifySelection(){if(listener!=null)listener.changed(startMs,endMs);}
    private float pixelAt(long ms){return (float)((ms-offsetMs)/Math.max(1,viewportMs)*getWidth());}
    private long timeAt(float x){
        return Math.max(0,Math.min(durationMs,Math.round(offsetMs+
            x/Math.max(1,getWidth())*viewportMs)));
    }
    private void line(Canvas c,int col,float stroke,float x1,float y1,float x2,float y2){
        paint.setColor(col);paint.setStrokeWidth(stroke);c.drawLine(x1,y1,x2,y2,paint);
    }
    @Override protected void onDraw(Canvas c){
        super.onDraw(c);
        int w=getWidth(),h=getHeight();
        if(w<=0||h<=0)return;
        float top=dp(31),bottom=h-dp(35),center=(top+bottom)/2;
        float half=Math.max(dp(10),(bottom-top)/2-dp(8));
        float inset=Math.max(1f,dp(1));
        paint.setColor(AppleStyle.CANVAS);
        c.drawRect(inset,top,w-inset,bottom,paint);
        line(c,AppleStyle.SEPARATOR,dp(1),inset,center,w-inset,center);
        if(peaks.length>0 && totalPeaks>0){
            for(int x=0;x<w;x+=2){
                double left=(offsetMs+(double)x/w*viewportMs)/durationMs*totalPeaks;
                double right=(offsetMs+(double)(x+2)/w*viewportMs)/durationMs*totalPeaks;
                int a=Math.max(0,(int)left);
                if(a>=peaks.length)continue; // This part has not been decoded yet.
                int b=Math.max(a+1,Math.min(peaks.length,(int)Math.ceil(right)));
                float peak=0;
                for(int i=a;i<b;i++)peak=Math.max(peak,peaks[i]);
                float amp=Math.max(dp(.8f),Math.min(half,peak*half));
                line(c,AppleStyle.SECONDARY,dp(1.5f),x+1,center-amp,x+1,center+amp);
            }
        }else{
            paint.setColor(muted);paint.setTextSize(dp(14));paint.setTextAlign(Paint.Align.CENTER);
            c.drawText("파형 분석 중...",w/2f,center+dp(5),paint);
        }
        float a=pixelAt(startMs),b=pixelAt(endMs);
        paint.setColor((AppleStyle.ACCENT&0x00ffffff)|0x24000000);
        c.drawRect(Math.max(0,a),top,Math.min(w,b),bottom,paint);
        line(c,red,dp(2.5f),a,top,a,bottom);
        line(c,red,dp(2.5f),b,top,b,bottom);
        if(playheadMs>=0){
            float play=pixelAt(playheadMs);
            if(play>=0&&play<=w)line(c,AppleStyle.INK,dp(2f),play,top,play,bottom);
        }
        paint.setColor(red);
        c.drawCircle(a,top+dp(8),dp(6),paint);
        c.drawCircle(b,bottom-dp(8),dp(6),paint);
        paint.setTextAlign(Paint.Align.LEFT);
        paint.setColor(AppleStyle.SECONDARY);paint.setTextSize(dp(11));
        c.drawText("화면 범위 "+format((long)offsetMs)+" — "+format(
            Math.min(durationMs,(long)(offsetMs+viewportMs))),dp(10),dp(18),paint);
        c.drawText("양쪽 손잡이를 끌어 구간 선택 · 두 손가락으로 확대",dp(10),h-dp(9),paint);
    }
    private String format(long ms){
        long t=Math.max(0,ms)/1000L;
        return String.format(java.util.Locale.US,"%02d:%02d:%02d",t/3600,(t/60)%60,t%60);
    }
    @Override public boolean onTouchEvent(MotionEvent event){
        if(!isEnabled())return false;
        scaler.onTouchEvent(event);
        switch(event.getActionMasked()){
            case MotionEvent.ACTION_DOWN:
                downX=event.getX();lastX=downX;moved=false;zooming=false;multiTouched=false;
                gestureStart=startMs;gestureEnd=endMs;
                float a=pixelAt(startMs),b=pixelAt(endMs);
                float near=dp(23);
                if(Math.abs(downX-a)<near)drag=1;
                else if(Math.abs(downX-b)<near)drag=2;
                else if(downX>a && downX<b)drag=3;
                else drag=4;
                getParent().requestDisallowInterceptTouchEvent(true);
                return true;
            case MotionEvent.ACTION_POINTER_DOWN:
                multiTouched=true;drag=0;getParent().requestDisallowInterceptTouchEvent(true);return true;
            case MotionEvent.ACTION_MOVE:
                if(scaler.isInProgress()||event.getPointerCount()>1){lastX=event.getX();return true;}
                float x=event.getX();
                if(Math.abs(x-downX)>dp(5))moved=true;
                if(drag==1)setSelection(Math.min(timeAt(x),endMs-1),endMs);
                else if(drag==2)setSelection(startMs,Math.max(timeAt(x),startMs+1));
                else if(drag==3 && moved){
                    offsetMs=clampOffset(offsetMs+(lastX-x)/Math.max(1,getWidth())*viewportMs,viewportMs);
                    invalidate();
                }
                lastX=x;return true;
            case MotionEvent.ACTION_CANCEL:
            case MotionEvent.ACTION_UP:
                if(!multiTouched&&!zooming&&!moved&&event.getActionMasked()==MotionEvent.ACTION_UP){
                    long t=timeAt(event.getX());
                    if(Math.abs(t-startMs)<=Math.abs(t-endMs))
                        setSelection(Math.min(t,endMs-1),endMs);
                    else setSelection(startMs,Math.max(t,startMs+1));
                }
                if(commitListener!=null&&(gestureStart!=startMs||gestureEnd!=endMs))
                    commitListener.committed(startMs,endMs);
                drag=0;
                getParent().requestDisallowInterceptTouchEvent(false);
                return true;
        }
        return true;
    }
}
