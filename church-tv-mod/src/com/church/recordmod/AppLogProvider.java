package com.church.recordmod;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;

/** Read-only provider for the single exported error-log file ("오류 로그 보내기"). */
public final class AppLogProvider extends ContentProvider {
    /** {@code <applicationId>.logprovider}, bound from the running package (see SavedPlaybackProvider). */
    private static volatile String boundAuthority;

    static void bindAuthority(Context context){
        if(context!=null)boundAuthority=context.getPackageName()+".logprovider";
    }

    public static String authority(Context context){
        bindAuthority(context);
        return boundAuthority;
    }
    static final String FILE_NAME="logosbox-error-log.txt";

    static File exportDir(Context context){return new File(context.getCacheDir(),"shared_logs");}
    static File exportFile(Context context){return new File(exportDir(context),FILE_NAME);}
    public static Uri uri(Context context){return Uri.parse("content://"+authority(context)+"/"+FILE_NAME);}

    @Override public boolean onCreate(){bindAuthority(getContext());return true;}
    private File fileFor(Uri uri)throws FileNotFoundException{
        if(uri==null||!FILE_NAME.equals(uri.getLastPathSegment()))throw new FileNotFoundException("unknown");
        File file=exportFile(getContext());
        if(!file.isFile())throw new FileNotFoundException("missing");
        return file;
    }
    @Override public ParcelFileDescriptor openFile(Uri uri,String mode)throws FileNotFoundException{
        if(mode!=null&&mode.contains("w"))throw new FileNotFoundException("read only");
        return ParcelFileDescriptor.open(fileFor(uri),ParcelFileDescriptor.MODE_READ_ONLY);
    }
    @Override public String getType(Uri uri){return "text/plain";}
    @Override public Cursor query(Uri uri,String[] projection,String selection,String[] args,String sort){
        File file;
        try{file=fileFor(uri);}catch(FileNotFoundException missing){return null;}
        String[] columns=projection==null?new String[]{OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE}:projection;
        MatrixCursor cursor=new MatrixCursor(columns,1);
        Object[] row=new Object[columns.length];
        for(int i=0;i<columns.length;i++){
            if(OpenableColumns.DISPLAY_NAME.equals(columns[i]))row[i]=FILE_NAME;
            else if(OpenableColumns.SIZE.equals(columns[i]))row[i]=file.length();
        }
        cursor.addRow(row);
        return cursor;
    }
    @Override public Uri insert(Uri uri,ContentValues values){throw new UnsupportedOperationException();}
    @Override public int delete(Uri uri,String selection,String[] args){return 0;}
    @Override public int update(Uri uri,ContentValues values,String selection,String[] args){return 0;}
}
