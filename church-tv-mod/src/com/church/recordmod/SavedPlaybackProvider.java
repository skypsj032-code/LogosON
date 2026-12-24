package com.church.recordmod;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;

/**
 * Read-only provider for a temporary repaired recording.
 * Android's media process reads the file descriptor through this content URI,
 * so playback does not depend on access to app-private filesystem paths.
 */
public final class SavedPlaybackProvider extends ContentProvider {
    /**
     * {@code <applicationId>.savedplayback}. Bound from the running package so the
     * direct install and the Play Store install never share a provider authority on one device.
     */
    private static volatile String boundAuthority;

    static void bindAuthority(android.content.Context context){
        if(context!=null)boundAuthority=context.getPackageName()+".savedplayback";
    }

    public static String authority(){
        String value=boundAuthority;
        if(value==null)throw new IllegalStateException("saved playback authority is not bound");
        return value;
    }

    public static String authority(android.content.Context context){
        bindAuthority(context);
        return authority();
    }

    public static File recoveryDirectory(android.content.Context context) throws IOException {
        bindAuthority(context);
        File cache=context.getExternalCacheDir();
        if(cache==null)cache=context.getCacheDir();
        if(cache==null)throw new IOException("영상 복구 임시 저장소가 없습니다");
        File dir=new File(cache,"saved_playback");
        if(!dir.isDirectory()&&!dir.mkdirs())throw new IOException("영상 복구 폴더를 만들지 못했습니다");
        return dir;
    }
    public static Uri uriFor(File file){
        return new Uri.Builder().scheme("content").authority(authority())
            .appendPath("temp").appendPath(file.getName()).build();
    }
    @Override public boolean onCreate(){bindAuthority(getContext());return true;}
    private File resolve(Uri uri)throws FileNotFoundException {
        if(uri==null||!authority().equals(uri.getAuthority()) ||uri.getPathSegments().size()!=2)
            throw new FileNotFoundException("허용되지 않은 경로");
        try {
            if("share".equals(uri.getPathSegments().get(0)))
                throw new FileNotFoundException("공유 프록시는 파일 경로가 아닙니다");
            if("download".equals(uri.getPathSegments().get(0)))
                return OfflineStore.file(getContext(),OfflineStore.find(getContext(),uri));
            if(!"temp".equals(uri.getPathSegments().get(0)))
                throw new FileNotFoundException("허용되지 않은 경로");
            File root=recoveryDirectory(getContext()).getCanonicalFile();
            File file=new File(root,uri.getLastPathSegment()).getCanonicalFile();
            if(!root.equals(file.getParentFile())||!file.isFile())
                throw new FileNotFoundException("임시 녹화 파일이 없어요");
            return file;
        }catch(IOException error){
            throw new FileNotFoundException(error.getMessage());
        }
    }
    @Override public ParcelFileDescriptor openFile(Uri uri,String mode)
            throws FileNotFoundException {
        if(!"r".equals(mode))throw new FileNotFoundException("읽기만 지원");
        RecordingShare.Ticket share=RecordingShare.ticket(uri);
        if(share!=null){
            try{
                ParcelFileDescriptor original=getContext().getContentResolver()
                    .openFileDescriptor(share.source,"r");
                if(original==null)throw new FileNotFoundException("공유 파일을 열 수 없습니다");
                return original;
            }catch(FileNotFoundException missing){throw missing;}
            catch(Exception error){throw new FileNotFoundException(error.getMessage());}
        }
        return ParcelFileDescriptor.open(resolve(uri),ParcelFileDescriptor.MODE_READ_ONLY);
    }
    @Override public String getType(Uri uri){
        RecordingShare.Ticket share=RecordingShare.ticket(uri);
        if(share!=null)return share.mime;
        OfflineStore.Item item=OfflineStore.find(getContext(),uri);
        if(item!=null)return item.mime;
        String name=uri==null?"":uri.getLastPathSegment();
        if(name!=null){
            String lower=name.toLowerCase(java.util.Locale.ROOT);
            if(lower.endsWith(".m4a"))return "audio/mp4";
            if(lower.endsWith(".mp3"))return "audio/mpeg";
            if(lower.endsWith(".wav"))return "audio/wav";
            if(lower.endsWith(".aac"))return "audio/aac";
            if(lower.endsWith(".ts")||lower.endsWith(".m2ts"))return "video/mp2t";
        }
        return "video/mp4";
    }
    @Override public Cursor query(Uri u,String[] p,String s,String[] a,String sort){
        RecordingShare.Ticket share=RecordingShare.ticket(u);
        OfflineStore.Item item=OfflineStore.find(getContext(),u);
        File temp=null;
        if(share==null&&item==null){
            try{temp=resolve(u);}catch(FileNotFoundException error){return null;}
        }
        String[] cols=p==null?new String[]{android.provider.OpenableColumns.DISPLAY_NAME,
            android.provider.OpenableColumns.SIZE}:p;
        android.database.MatrixCursor cursor=new android.database.MatrixCursor(cols,1);
        Object[] row=new Object[cols.length];
        for(int i=0;i<cols.length;i++){
            if(android.provider.OpenableColumns.DISPLAY_NAME.equals(cols[i]))
                row[i]=share!=null?share.displayName:item!=null?item.displayName():temp.getName();
            else if(android.provider.OpenableColumns.SIZE.equals(cols[i])){
                if(share!=null){
                    try(ParcelFileDescriptor probe=getContext().getContentResolver()
                            .openFileDescriptor(share.source,"r")){
                        row[i]=probe==null?0L:probe.getStatSize();
                    }catch(Exception ignored){row[i]=0L;}
                }else row[i]=item!=null?item.bytes:temp.length();
            }
        }
        cursor.addRow(row);return cursor;
    }
    @Override public Uri insert(Uri u,ContentValues v){
        throw new UnsupportedOperationException("읽기 전용");
    }
    @Override public int delete(Uri u,String s,String[] a){
        throw new UnsupportedOperationException("읽기 전용");
    }
    @Override public int update(Uri u,ContentValues v,String s,String[] a){
        throw new UnsupportedOperationException("읽기 전용");
    }
}
