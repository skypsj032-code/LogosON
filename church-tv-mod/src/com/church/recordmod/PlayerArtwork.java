package com.church.recordmod;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.os.Handler;
import android.os.Looper;
import android.util.LruCache;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Thumbnail fetch for the player (next-video card, ambient backdrop) and its representative color. */
final class PlayerArtwork {
    interface Result { void loaded(Bitmap bitmap); }
    private static final ExecutorService WORKERS=Executors.newFixedThreadPool(2);
    private static final LruCache<String,Bitmap> CACHE=new LruCache<>(12);
    private static final Handler MAIN=new Handler(Looper.getMainLooper());
    /** Fixed ambient colors from the approved A draft (sunrise), used when no image is available. */
    static final int FALLBACK_TOP=0xff4f5ca6,FALLBACK_BOTTOM=0xffffd59c;
    private PlayerArtwork(){}

    static void load(String url,int targetPx,Result result){
        String address=PosterImages.absolute(url);
        if(address==null){result.loaded(null);return;}
        String key=targetPx+"\n"+address;
        Bitmap cached=CACHE.get(key);
        if(cached!=null){result.loaded(cached);return;}
        WORKERS.execute(()->{
            Bitmap bmp=null;
            HttpURLConnection conn=null;
            try{
                conn=(HttpURLConnection)new URL(address).openConnection();
                conn.setConnectTimeout(7000);
                conn.setReadTimeout(7000);
                conn.setInstanceFollowRedirects(true);
                conn.setRequestProperty("User-Agent","YonseiChurchMobile/1.0 Android");
                if(conn.getResponseCode()==200){
                    InputStream in=conn.getInputStream();
                    ByteArrayOutputStream out=new ByteArrayOutputStream();
                    byte[] buffer=new byte[8192];
                    int n;
                    while((n=in.read(buffer))!=-1){
                        if(out.size()+n>4*1024*1024)break;
                        out.write(buffer,0,n);
                    }
                    in.close();
                    byte[] bytes=out.toByteArray();
                    BitmapFactory.Options options=new BitmapFactory.Options();
                    options.inJustDecodeBounds=true;
                    BitmapFactory.decodeByteArray(bytes,0,bytes.length,options);
                    options.inSampleSize=1;
                    int edge=Math.max(options.outWidth,options.outHeight);
                    while(options.inSampleSize<32&&edge/options.inSampleSize/2>=targetPx)options.inSampleSize*=2;
                    options.inJustDecodeBounds=false;
                    bmp=BitmapFactory.decodeByteArray(bytes,0,bytes.length,options);
                    if(bmp!=null)CACHE.put(key,bmp);
                }
            }catch(Exception error){
                AppLog.w("LogosboxPlayer","Artwork load failed",error);
            }finally{
                if(conn!=null)conn.disconnect();
            }
            Bitmap done=bmp;
            MAIN.post(()->result.loaded(done));
        });
    }

    /** Average color of a picture, nudged toward mid lightness so text stays readable on the gradient. */
    static int representative(Bitmap bitmap){
        if(bitmap==null||bitmap.isRecycled())return FALLBACK_TOP;
        try{
            return tone(bitmap);
        }catch(Exception ignored){return FALLBACK_TOP;}
    }

    /** Second ambient color: average of the lower half of the picture, so the gradient has two tones. */
    static int secondary(Bitmap bitmap,int fallback){
        if(bitmap==null||bitmap.isRecycled())return fallback;
        try{
            int h=bitmap.getHeight();
            Bitmap half=Bitmap.createBitmap(bitmap,0,h/2,bitmap.getWidth(),Math.max(1,h-h/2));
            int c=tone(half);
            if(half!=bitmap)half.recycle();
            return c;
        }catch(Exception ignored){return fallback;}
    }

    /** Average color with saturation lifted, so a mixed frame does not fade to gray. */
    private static int tone(Bitmap bitmap){
        Bitmap one=Bitmap.createScaledBitmap(bitmap,1,1,true);
        int c=one.getPixel(0,0);
        if(one!=bitmap)one.recycle();
        float[] hsv=new float[3];
        Color.colorToHSV(c,hsv);
        hsv[1]=Math.min(1f,Math.max(hsv[1]*1.6f,hsv[1]>0.04f?.28f:hsv[1]));
        hsv[2]=Math.max(.35f,Math.min(.75f,hsv[2]));
        return Color.HSVToColor(hsv);
    }

    /** Cheap blur stand-in below Android 12: a tiny copy scaled back up by the ImageView. */
    static Bitmap soften(Bitmap bitmap){
        if(bitmap==null)return null;
        try{
            int w=Math.max(1,bitmap.getWidth()/24),h=Math.max(1,bitmap.getHeight()/24);
            return Bitmap.createScaledBitmap(bitmap,w,h,true);
        }catch(Exception ignored){return bitmap;}
    }

    static int blend(int a,int b,float t){
        float u=1f-t;
        return Color.argb((int)(Color.alpha(a)*u+Color.alpha(b)*t),(int)(Color.red(a)*u+Color.red(b)*t),
            (int)(Color.green(a)*u+Color.green(b)*t),(int)(Color.blue(a)*u+Color.blue(b)*t));
    }
}
