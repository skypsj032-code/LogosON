package com.church.recordmod;

import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;

/** Share intents with a human title while the original MediaStore entry stays unchanged. */
public final class RecordingShare {
    static final class Ticket {
        final Uri source;
        final String displayName;
        final String mime;
        Ticket(Uri source,String displayName,String mime){
            this.source=source;
            this.displayName=displayName;
            this.mime=mime==null?"application/octet-stream":mime;
        }
    }
  private static final Object LOCK=new Object();
    private static final Map<String,Ticket> ACTIVE=new HashMap<>();

    private RecordingShare(){}

    static String displayFilename(Context context,Uri uri,String storageName,String mime){
        OfflineStore.Item offline=OfflineStore.find(context,uri);
        if(offline!=null)return offline.displayName();
        return RecordingNamePolicy.shareFilename(storageName,mime);
    }

    static Uri uriFor(Context context,Uri source,String displayName,String mime){
        if(source==null)throw new IllegalArgumentException("공유할 파일이 없습니다");
        if(SavedPlaybackProvider.authority().equals(source.getAuthority()))return source;
        String token=UUID.randomUUID().toString();
        Uri wrapped=new Uri.Builder().scheme("content").authority(SavedPlaybackProvider.authority())
            .appendPath("share").appendPath(token).build();
        synchronized(LOCK){
            if(ACTIVE.size()>8)ACTIVE.clear();
            ACTIVE.put(token,new Ticket(source,displayName,mime));
        }
        return wrapped;
    }

    static Ticket ticket(Uri providerUri){
        if(providerUri==null||!SavedPlaybackProvider.authority().equals(providerUri.getAuthority()))return null;
        if(providerUri.getPathSegments().size()!=2||!"share".equals(providerUri.getPathSegments().get(0)))
            return null;
        synchronized(LOCK){return ACTIVE.get(providerUri.getLastPathSegment());}
    }

    static Intent sendIntent(Context context,Uri shareUri,String displayName,String mime){
        String type=mime==null||mime.isEmpty()?"*/*":mime;
        Intent send=new Intent(Intent.ACTION_SEND);
        send.setType(type);
        send.putExtra(Intent.EXTRA_STREAM,shareUri);
        send.putExtra(Intent.EXTRA_TITLE,displayName);
        send.putExtra(Intent.EXTRA_SUBJECT,displayName);
        send.setClipData(ClipData.newUri(context.getContentResolver(),displayName,shareUri));
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        return send;
    }
}