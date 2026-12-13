package com.church.recordmod;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.os.ParcelFileDescriptor;
import android.provider.MediaStore;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/** Durable, app-owned raw captures. Nothing is removed until an output is saved. */
public final class RecordingRecovery {
    private RecordingRecovery(){}

    public static File directory(Context context)throws IOException {
        File base=context.getExternalFilesDir(null);
        if(base==null)base=context.getFilesDir();
        if(base==null)throw new IOException("녹화 원본 보관 위치가 없습니다");
        File dir=new File(base,"recording_recovery");
        if(!dir.isDirectory()&&!dir.mkdirs())throw new IOException("녹화 원본 보관함을 만들지 못했습니다");
        return dir;
    }
    public static File createCapture(Context context,boolean audio,boolean hls)throws IOException {
        return File.createTempFile((audio?"capture_audio_":"capture_video_")+
            System.currentTimeMillis()+"_",hls?".ts":".mp4",
            directory(context));
    }
    private static long startedAt(File raw){
        String name=raw.getName();
        String prefix=name.startsWith("capture_audio_")?"capture_audio_":"capture_video_";
        try{
            String timestamp=name.substring(prefix.length(),name.indexOf('_',prefix.length()));
            long value=Long.parseLong(timestamp);
            if(value>0&&value<=raw.lastModified())return value;
        }catch(Exception ignored){}
        return raw.lastModified(); // Older recovery files did not encode their start.
    }
    public static List<File> pending(Context context){
        ArrayList<File> found=new ArrayList<File>();
        try{
            File[] files=directory(context).listFiles();
            if(files!=null)for(File f:files){
                String n=f.getName();
                if(f.isFile()&&f.length()>=512&&
                    (n.startsWith("capture_video_")||n.startsWith("capture_audio_"))&&
                    !RecordingService.isActiveCapture(f))found.add(f);
            }
        }catch(IOException error){AppLog.w("LogosboxRecovery","Cannot list captures",error);}
        Collections.sort(found,new Comparator<File>(){
            public int compare(File a,File b){return Long.compare(b.lastModified(),a.lastModified());}
        });
        return found;
    }
    private static void checkOwned(Context context,File file)throws IOException{
        if(file==null||!file.isFile()||file.length()<512||RecordingService.isActiveCapture(file)||
           !directory(context).getCanonicalFile().equals(file.getCanonicalFile().getParentFile())||
           !(file.getName().startsWith("capture_audio_")||file.getName().startsWith("capture_video_")))
            throw new IOException("복구할 원본 파일을 찾지 못했거나 녹화 중입니다");
    }
    public static boolean discard(Context context,File file)throws IOException{
        checkOwned(context,file);
        return file.delete();
    }
    public static final class Result {
        public final Uri uri;
        public final String name;
        public final boolean rawFallback;
        Result(Uri uri,String name,boolean rawFallback){this.uri=uri;this.name=name;this.rawFallback=rawFallback;}
    }

    /** Retry finalization and publish; any error leaves the original capture intact. */
    public static Result restore(Context context,File raw)throws IOException{
        checkOwned(context,raw);
        if(Build.VERSION.SDK_INT<29)throw new IOException("복구 저장은 Android 10 이상에서 지원합니다");
        boolean wantedAudio=raw.getName().startsWith("capture_audio_");
        boolean hls=raw.getName().endsWith(".ts");
        File converted=null;
        File source=raw;
        String extension=hls?".m2ts":".mp4";
        String mime=hls?"video/mp2t":"video/mp4";
        boolean rawFallback=true;
        Uri saved=null;
        boolean published=false;
        ContentResolver resolver=context.getContentResolver();
        try{
            if(hls||wantedAudio){
                File temp=context.getCacheDir();
                converted=File.createTempFile("recover_output_",wantedAudio?".m4a":".mp4",temp);
                try{
                    StreamFinalizer.remux(raw,converted,wantedAudio);
                    boolean expectedAudio=!wantedAudio&&StreamFinalizer.hasTrack(raw,"audio/");
                    StreamFinalizer.verifyPlayable(converted,wantedAudio,expectedAudio);
                    source=converted;
                    extension=wantedAudio?".m4a":".mp4";
                    mime=wantedAudio?"audio/mp4":"video/mp4";
                    rawFallback=false;
                }catch(Exception unavailable){
                    AppLog.w("LogosboxRecovery","Saving original capture; conversion unavailable",unavailable);
                }
            }
            String name=RecordingNames.generatedName(wantedAudio,extension,startedAt(raw),raw.lastModified());
            boolean audio=mime.startsWith("audio/");
            ContentValues values=new ContentValues();
            values.put(MediaStore.MediaColumns.DISPLAY_NAME,name);
            values.put(MediaStore.MediaColumns.MIME_TYPE,mime);
            values.put(MediaStore.MediaColumns.RELATIVE_PATH,
                (audio?Environment.DIRECTORY_MUSIC:Environment.DIRECTORY_MOVIES)+
                (audio?"/연세중앙교회 녹음":"/연세중앙교회 녹화"));
            values.put(MediaStore.MediaColumns.IS_PENDING,1);
            saved=resolver.insert(audio?MediaStore.Audio.Media.EXTERNAL_CONTENT_URI:
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,values);
            if(saved==null)throw new IOException("저장 위치를 만들지 못했습니다");
            long written=0;
            try(FileInputStream input=new FileInputStream(source);
                OutputStream output=resolver.openOutputStream(saved,"w")){
                if(output==null)throw new IOException("저장할 파일을 열지 못했습니다");
                byte[] buffer=new byte[65536];int count;
                while((count=input.read(buffer))!=-1){
                    if(Thread.currentThread().isInterrupted())throw new IOException("저장 작업이 중단됐습니다");
                    output.write(buffer,0,count);written+=count;
                }
                output.flush();
            }
            if(written!=source.length()||written<512)throw new IOException("복구 파일이 끝까지 저장되지 않았습니다");
            try(ParcelFileDescriptor descriptor=resolver.openFileDescriptor(saved,"r")){
                if(descriptor==null)throw new IOException("저장한 파일을 다시 열 수 없습니다");
                long size=descriptor.getStatSize();
                if(size>=0&&size!=written)throw new IOException("저장된 파일 크기가 일치하지 않습니다");
            }
            ContentValues ready=new ContentValues();
            ready.put(MediaStore.MediaColumns.IS_PENDING,0);
            if(resolver.update(saved,ready,null,null)<1)throw new IOException("복구 파일 공개 처리에 실패했습니다");
            published=true;
            RecordingNames.enqueue(context,saved,name,mime);
            if(!raw.delete())AppLog.w("LogosboxRecovery","Saved recovery copy; original retained");
            return new Result(saved,name,rawFallback);
        }catch(Exception error){
            if(saved!=null&&!published)try{resolver.delete(saved,null,null);}catch(Exception ignored){}
            if(error instanceof IOException)throw (IOException)error;
            throw new IOException("원본은 보관 중입니다. 저장 실패: "+error.getMessage(),error);
        }finally{if(converted!=null)converted.delete();}
    }
}
