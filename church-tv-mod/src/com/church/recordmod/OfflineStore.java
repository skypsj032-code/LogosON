package com.church.recordmod;

import android.content.Context;
import android.net.Uri;
import org.json.JSONObject;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

/** Completed downloads live in app-owned durable storage, not the evictable cache. */
final class OfflineStore {
    static final class Item {
        final String filename,title,mime,date,identity;final long bytes,created,durationMs;
        Item(String filename,String title,String mime,String date,long bytes,long created){
            this(filename,title,mime,date,bytes,created,0,"");
        }
        Item(String filename,String title,String mime,String date,long bytes,long created,long durationMs,String identity){
            this.filename=filename;this.title=title;this.mime=mime;this.date=date;this.bytes=bytes;this.created=created;
            this.durationMs=durationMs;this.identity=identity==null?"":identity;
        }
        Uri uri(){return new Uri.Builder().scheme("content").authority(SavedPlaybackProvider.authority())
            .appendPath("download").appendPath(filename).build();}
        String displayName(){
            int dot=filename.lastIndexOf('.');
            return title+(dot<0?"":filename.substring(dot));
        }
    }
    private OfflineStore(){}
    static File directory(Context context)throws IOException{
        File base=context.getExternalFilesDir(null);
        if(base==null)base=context.getFilesDir();
        if(base==null)throw new IOException("다운로드 보관 공간이 없습니다");
        File dir=new File(base,"offline_downloads");
        if(!dir.isDirectory()&&!dir.mkdirs())throw new IOException("다운로드 폴더를 만들지 못했습니다");
        return dir;
    }
    static File temporary(Context context,String suffix)throws IOException{
        return File.createTempFile("download_",suffix,directory(context));
    }
    static synchronized Item commit(Context context,File source,String title,String mime,String date,String extension)throws IOException{
        return commit(context,source,title,mime,date,extension,0,"");
    }
    static synchronized Item commit(Context context,File source,String title,String mime,String date,String extension,
                                    long durationMs,String identity)throws IOException{
        if(source==null||!source.isFile()||source.length()<512)throw new IOException("저장할 파일이 비어 있습니다");
        if(!extension.matches("\\.(mp4|m4a|m2ts|aac|mp3|ogg|webm)"))throw new IOException("지원하지 않는 파일 형식입니다");
        File dir=directory(context);
        if(!dir.getCanonicalFile().equals(source.getCanonicalFile().getParentFile()))
            throw new IOException("잘못된 다운로드 경로입니다");
        String filename=UUID.randomUUID().toString()+extension;
        File target=new File(dir,filename),meta=new File(dir,filename+".json"),pending=new File(dir,filename+".json.tmp");
        if(!source.renameTo(target))throw new IOException("다운로드 파일을 보관하지 못했습니다");
        try{
            String name=(title==null||title.trim().isEmpty())?"저장한 영상":title.trim();
            if(name.length()>160)name=name.substring(0,160);
            long created=System.currentTimeMillis();
            JSONObject json=new JSONObject();
            json.put("filename",filename);json.put("title",name);json.put("mime",mime);
            json.put("date",date==null?"":date);json.put("created",created);json.put("bytes",target.length());
            json.put("durationMs",Math.max(0,durationMs));json.put("identity",identity==null?"":identity);
            try(FileOutputStream out=new FileOutputStream(pending)){
                out.write(json.toString().getBytes("UTF-8"));out.flush();out.getFD().sync();
            }
            if(!pending.renameTo(meta))throw new IOException("다운로드 정보를 저장하지 못했습니다");
            return new Item(filename,name,mime,date==null?"":date,target.length(),created,Math.max(0,durationMs),identity);
        }catch(Exception error){
            pending.delete();target.delete();
            if(error instanceof IOException)throw (IOException)error;
            throw new IOException("다운로드 정보를 저장하지 못했습니다",error);
        }
    }
    static synchronized List<Item> list(Context context){
        List<Item> result=new ArrayList<>();
        try{
            File[] files=directory(context).listFiles();
            if(files!=null)for(File f:files)if(f.getName().endsWith(".json")){
                Item item=read(context,f);
                if(item!=null)result.add(item);
            }
        }catch(IOException error){AppLog.w("LogosboxOffline","Cannot list downloads",error);}
        return result;
    }
    static synchronized Item find(Context context,Uri uri){
        if(uri==null||!SavedPlaybackProvider.authority(context).equals(uri.getAuthority())||
           uri.getPathSegments().size()!=2||!"download".equals(uri.getPathSegments().get(0)))return null;
        try{
            String name=uri.getLastPathSegment();
            if(!safeName(name))return null;
            return read(context,new File(directory(context),name+".json"));
        }catch(IOException error){return null;}
    }
    static synchronized Item findSaved(Context context,String identity,String title,String date){
        for(Item item:list(context)){
            if(!item.identity.isEmpty()&&item.identity.equals(identity))return item;
            if(!OfflineIdentity.isAudio(identity)&&item.identity.isEmpty()&&title!=null&&title.equals(item.title)&&date!=null&&
               !date.isEmpty()&&date.equals(item.date))return item;
        }
        return null;
    }
    static synchronized Item findSermon(Context context,String content,String title,String alternate,String date,String url){
        return findSermon(context,content,title,alternate,date,url,false);
    }
    static synchronized Item findSermon(Context context,String content,String title,String alternate,String date,String url,boolean audioOnly){
        for(Item item:list(context))if(OfflineIdentity.matches(item.identity,item.title,item.date,
            content,title,alternate,date,url,audioOnly))return item;
        return null;
    }
    static File thumbnail(Context context,Item item)throws IOException{
        if(item==null||!safeName(item.filename))throw new IOException("다운로드 파일을 찾지 못했습니다");
        return new File(directory(context),item.filename+".thumb");
    }
    static File file(Context context,Item item)throws IOException{
        if(item==null||!safeName(item.filename))throw new IOException("다운로드 파일을 찾지 못했습니다");
        File root=directory(context).getCanonicalFile();
        File file=new File(root,item.filename).getCanonicalFile();
        if(!root.equals(file.getParentFile())||!file.isFile()||file.length()!=item.bytes)
            throw new IOException("다운로드 파일이 없거나 손상되었습니다");
        return file;
    }
    static synchronized String renameDisplayTitle(Context context,Uri uri,String targetFullName)throws IOException{
        Item item=find(context,uri);
        if(item==null)throw new IOException("다운로드 파일을 찾지 못했습니다");
        int dot=item.filename.lastIndexOf('.');
        String ext=dot>=0?item.filename.substring(dot):"";
        String base=targetFullName==null?"":targetFullName.trim();
        if(!ext.isEmpty()&&base.toLowerCase(java.util.Locale.ROOT).endsWith(ext.toLowerCase(java.util.Locale.ROOT)))
            base=base.substring(0,base.length()-ext.length()).trim();
        if(base.length()==0)throw new IOException("이름을 입력해 주세요");
        if(base.length()>160)base=base.substring(0,160).trim();
        File meta=new File(directory(context),item.filename+".json");
        try{
            byte[] bytes=new byte[(int)meta.length()];
            try(FileInputStream in=new FileInputStream(meta)){
                int at=0,n;while(at<bytes.length&&(n=in.read(bytes,at,bytes.length-at))>0)at+=n;
                if(at!=bytes.length)throw new IOException("다운로드 정보를 읽지 못했습니다");
            }
            JSONObject json=new JSONObject(new String(bytes,"UTF-8"));
            json.put("title",base);
            File pending=new File(directory(context),item.filename+".json.tmp");
            try(FileOutputStream out=new FileOutputStream(pending)){
                out.write(json.toString().getBytes("UTF-8"));out.flush();out.getFD().sync();
            }
            if(!pending.renameTo(meta))throw new IOException("다운로드 이름을 저장하지 못했습니다");
            return base+ext;
        }catch(IOException error){throw error;}
        catch(Exception error){throw new IOException("다운로드 이름을 저장하지 못했습니다",error);}
    }
    static synchronized boolean remove(Context context,Uri uri)throws IOException{
        Item item=find(context,uri);
        if(item==null)return false;
        File data=file(context,item);
        if(!data.delete())throw new IOException("다운로드 파일을 삭제하지 못했습니다");
        thumbnail(context,item).delete();
        File meta=new File(directory(context),item.filename+".json");
        if(!meta.delete())AppLog.w("LogosboxOffline","Removed data but metadata remained");
        return true;
    }
    private static boolean safeName(String value){
        return value!=null&&value.matches("[0-9a-f-]{36}\\.(mp4|m4a|m2ts|aac|mp3|ogg|webm)");
    }
    private static Item read(Context context,File meta){
        try{
            if(!meta.isFile()||meta.length()>65536)return null;
            byte[] bytes=new byte[(int)meta.length()];
            try(FileInputStream in=new FileInputStream(meta)){
                int at=0,n;while(at<bytes.length&&(n=in.read(bytes,at,bytes.length-at))>0)at+=n;
                if(at!=bytes.length)return null;
            }
            JSONObject json=new JSONObject(new String(bytes,"UTF-8"));
            String name=json.optString("filename","");
            if(!safeName(name)||!meta.getName().equals(name+".json"))return null;
            Item item=new Item(name,json.optString("title","저장한 영상"),json.optString("mime","video/mp4"),
                json.optString("date",""),json.optLong("bytes",-1),json.optLong("created",0),
                json.optLong("durationMs",0),json.optString("identity",""));
            file(context,item);
            return item;
        }catch(Exception ignored){return null;}
    }
}
