package com.church.recordmod;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import java.util.Map;

/** Android feature entry points. Only known components and app-owned downloads are accepted. */
public final class PhoneFeatures {
    private PhoneFeatures() {}
    private static String text(Map<?,?> args,String key) {
        Object value=args.get(key);
        return value instanceof String?(String)value:"";
    }
    private static int ms(Map<?,?> args,String key) {
        Object value=args.get(key);
        return value instanceof Number? (int)Math.max(0L,Math.min(Integer.MAX_VALUE,((Number)value).longValue())):0;
    }
    private static String remote(Map<?,?> args) {
        String url=text(args,"url");
        Uri uri=Uri.parse(url);
        if(!("https".equals(uri.getScheme())||"http".equals(uri.getScheme()))||uri.getHost()==null)
            throw new IllegalArgumentException("Invalid media URL");
        return url;
    }
    public static String download(Context c,Map<?,?> args) {
        return OfflineDownloadService.request(c,remote(args),text(args,"title"),text(args,"date"),
            text(args,"thumbnail"),text(args,"seq"),text(args,"alternate"),Boolean.TRUE.equals(args.get("audio")));
    }
    public static java.util.List<Map<String,Object>> downloadQueue(Context c) {
        java.util.List<Map<String,Object>> rows=new java.util.ArrayList<>();
        boolean active=OfflineDownloadService.isActive();
        String status=OfflineDownloadService.status();
        for(OfflineQueue.Job job:OfflineJobs.list(c)) {
            Map<String,Object> row=new java.util.HashMap<>();
            row.put("id",job.id);
            row.put("title",job.title);
            row.put("displayTitle",job.displayTitle());
            row.put("audioOnly",job.audioOnly());
            row.put("state",job.state);
            row.put("message",job.message);
            row.put("active",active);
            row.put("status","downloading".equals(job.state)&&status!=null?status:"");
            rows.add(row);
        }
        return rows;
    }
    public static String retryDownload(Context c,String id) {
        return OfflineDownloadService.retry(c,id);
    }
    public static void cancelDownload(Context c,String id) {
        OfflineDownloadService.cancel(c,id);
    }
    public static String resumeDownloads(Context c) {
        return OfflineDownloadService.resume(c);
    }
    public static void setDownloadQueueListener(Runnable listener) {
        OfflineJobs.setOnChanged(listener);
    }
    public static java.util.List<Map<String,Object>> legacySchedules(Context c) {
        java.util.List<Map<String,Object>> rows=new java.util.ArrayList<>();
        for(ScheduledRecordingManager.Job job:ScheduledRecordingManager.list(c)) {
            long next=ScheduledRecordingManager.nextStart(job,System.currentTimeMillis());
            Map<String,Object> row=new java.util.HashMap<>();
            row.put("legacy",true);
            row.put("legacyId",job.id);
            row.put("kind",RecordingService.MODE_AUDIO.equals(job.mode)?"audio":"video");
            row.put("minutes",job.durationMinutes);
            row.put("repeat",job.repeat);
            if(next>0)row.put("at",next);
            rows.add(row);
        }
        return rows;
    }
    public static boolean deleteLegacySchedule(Context c,int id) {
        ScheduledRecordingManager.delete(c,id);
        return true;
    }
    public static void open(Activity c,Map<?,?> args) {
        Intent intent;
        switch(text(args,"page")) {
            case "home": intent=new Intent(c,MobileHomeActivity.class); break;
            case "settings": intent=new Intent(c,SettingsActivity.class); break;
            case "library": intent=new Intent(c,RecordingLibraryActivity.class); break;
            case "notebook": intent=new Intent(c,RecordingLibraryActivity.class).putExtra("notebook_select",true); break;
            case "timer": intent=new Intent(c,RecordingScheduleActivity.class); break;
            case "renameSaved":
            case "shareSaved":
            case "notebookSaved":
            case "openSaved":
            case "saved": {
                Uri uri=Uri.parse(text(args,"uri"));
                if(!"content".equals(uri.getScheme())) throw new IllegalArgumentException();
                if((c.getPackageName()+".savedmedia").equals(uri.getAuthority())) {
                    uri=uri.buildUpon().authority(SavedPlaybackProvider.authority()).build();
                    if(OfflineStore.find(c,uri)==null) throw new IllegalArgumentException();
                } else if(!"media".equals(uri.getAuthority())) throw new IllegalArgumentException();
                String action=text(args,"page");
                String mime=c.getContentResolver().getType(uri);
                String title=text(args,"title");
                if("renameSaved".equals(action)){
                    if(SavedPlaybackProvider.authority().equals(uri.getAuthority())){
                        OfflineStore.Item item=OfflineStore.find(c,uri);
                        if(item==null)throw new IllegalArgumentException();
                        title=item.displayName();
                    }
                    intent=new Intent(c,RecordingNameActivity.class)
                        .putExtra(RecordingNameActivity.EXTRA_DIRECT_URI,uri.toString())
                        .putExtra(RecordingNameActivity.EXTRA_DIRECT_NAME,title)
                        .putExtra(RecordingNameActivity.EXTRA_DIRECT_MIME,mime);
                    break;
                }
                if("notebookSaved".equals(action)){
                    intent=NotebookShare.mediaIntent(c,uri,mime,title);
                    break;
                }
                if("openSaved".equals(action)){
                    // 5.26.184 (M6): same "다른 앱으로 재생" as the old saved-media screen.
                    Intent open=new Intent(Intent.ACTION_VIEW);
                    open.setDataAndType(uri,mime==null||mime.isEmpty()?"*/*":mime);
                    open.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    open.setClipData(android.content.ClipData.newUri(c.getContentResolver(),title,uri));
                    intent=Intent.createChooser(open,"영상/음성 앱 선택");
                    break;
                }
                if("shareSaved".equals(action)){
                    Intent share=new Intent(Intent.ACTION_SEND).setType(mime==null?"application/octet-stream":mime)
                        .putExtra(Intent.EXTRA_STREAM,uri).putExtra(Intent.EXTRA_TITLE,title)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    share.setClipData(android.content.ClipData.newUri(c.getContentResolver(),title,uri));
                    intent=Intent.createChooser(share,"파일 공유");
                    break;
                }
                intent=new Intent(c,RecordedMediaActivity.class)
                    .putExtra(RecordedMediaActivity.EXTRA_MEDIA_URI,uri.toString())
                    .putExtra(RecordedMediaActivity.EXTRA_FILENAME,text(args,"title"))
                    .putExtra(RecordedMediaActivity.EXTRA_MIME,c.getContentResolver().getType(uri));
                break;
            }
            case "player": {
                String url=remote(args),title=text(args,"title"),date=text(args,"date");
                boolean live=Boolean.TRUE.equals(args.get("live"));
                intent=new Intent(c,MobilePlayerActivity.class)
                    .putExtra(live?"liveUrl":"bannerUrl",url)
                    .putExtra("session_title",title).putExtra("session_date",date)
                    .putExtra("offline_title",title).putExtra("offline_thumbnail",text(args,"thumbnail"))
                    .putExtra("offline_id",text(args,"seq")).putExtra("offline_alt",text(args,"alternate"));
                int pos=ms(args,"position"), duration=ms(args,"duration");
                if(!live && SermonPlaybackResume.meaningful(pos,duration)) {
                    String key=SermonPlaybackResume.key(text(args,"seq"),text(args,"alternate"),url,date);
                    if(!key.isEmpty()) SermonPlaybackResume.save(c,key,pos,duration);
                }
                break;
            }
            default: throw new IllegalArgumentException("Unknown page");
        }
        c.startActivity(intent);
    }
}
