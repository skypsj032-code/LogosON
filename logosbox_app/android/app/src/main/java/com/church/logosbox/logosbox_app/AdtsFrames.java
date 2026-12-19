package com.church.logosbox.logosbox_app;

import java.nio.ByteBuffer;

/** Inspect complete AAC/ADTS access units without changing a buffer's position. */
final class AdtsFrames {
    private AdtsFrames(){}
    static int headerLength(ByteBuffer b,int at){return (b.get(at+1)&1)==1?7:9;}
    static int frameLength(ByteBuffer b,int at){
        return ((b.get(at+3)&3)<<11)|((b.get(at+4)&255)<<3)|((b.get(at+5)&0xe0)>>5);
    }
    static boolean isCompleteSequence(ByteBuffer b,int start,int end){
        if(start<0||end>b.limit()||start>=end)return false;
        int p=start;
        while(p<end){
            if(end-p<7||(b.get(p)&255)!=0xff||(b.get(p+1)&0xf6)!=0xf0)return false;
            int header=headerLength(b,p),frame=frameLength(b,p);
            int rateIndex=(b.get(p+2)>>2)&15;
            if(rateIndex>=13||(b.get(p+6)&3)!=0||frame<=header||frame>end-p)return false;
            p+=frame;
        }
        return p==end;
    }
    /** Preserve normal timestamps and move overlapping ADTS frames forward. */
    static final class Timeline {
        private final long step;
        private long previous=-1,shift=0;
        Timeline(int rate){step=Math.max(1,1024000000L/Math.max(1,rate));}
        long step(){return step;}
        long adjust(long input){
            long value=Math.max(0,input)+shift;
            if(previous>=0 && value<previous+step/2){
                long corrected=previous+step;
                shift+=corrected-value;value=corrected;
            }
            previous=value;
            return value;
        }
    }
}
