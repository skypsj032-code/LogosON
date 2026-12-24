package com.church.recordmod;

import android.content.Context;
import org.json.JSONArray;
import org.json.JSONObject;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.List;

/** App-private durable download requests. A process restart never means success. */
final class OfflineJobs {
    private static final String PREFS="logosbox_offline_jobs", DATA="queue";
    private static OfflineQueue queue;
    private static volatile Runnable onChanged;
    private OfflineJobs(){}
    static void setOnChanged(Runnable listener){onChanged=listener;}
    static void notifyChanged(){Runnable cb=onChanged;if(cb!=null){try{cb.run();}catch(Exception ignored){}}}
    static String key(String title,String date,String url){
        String name=title==null?"":title.trim();String day=date==null?"":date.trim();
        String input=name+"\n"+day+(name.isEmpty()?"\n"+(url==null?"":url):"");
        try{
            byte[] hash=MessageDigest.getInstance("SHA-256").digest(input.getBytes(StandardCharsets.UTF_8));
            StringBuilder out=new StringBuilder();for(byte b:hash)out.append(String.format(java.util.Locale.US,"%02x",b&255));
            return out.toString();
        }catch(Exception impossible){throw new IllegalStateException(impossible);}
    }
    private static void load(Context context){
        if(queue!=null)return;
        queue=new OfflineQueue();
        try{
            JSONArray entries=new JSONArray(context.getSharedPreferences(PREFS,Context.MODE_PRIVATE).getString(DATA,"[]"));
            for(int i=0;i<entries.length();i++){
                JSONObject o=entries.optJSONObject(i);if(o==null)continue;
                String id=o.optString("id",""),url=o.optString("url","");
                if(id.isEmpty()||!(url.startsWith("https://")||url.startsWith("http://")))continue;
                OfflineQueue.Job j=new OfflineQueue.Job(id,url,o.optString("title","영상"),
                    o.optString("date",""),o.optString("thumbnail",""));
                j.state=o.optString("state","waiting");j.message=o.optString("message","");
                if(!"waiting".equals(j.state)&&!"downloading".equals(j.state)&&!"failed".equals(j.state))j.state="failed";
                queue.restore(j);
            }
        }catch(Exception ignored){}
        boolean changed=queue.recoverInterrupted();
        for(OfflineQueue.Job job:queue.list()){
            if(OfflineStore.findSaved(context,job.id,job.title,job.date)!=null){queue.remove(job.id);changed=true;}
        }
        if(changed)save(context);
    }
    private static void save(Context context){
        JSONArray entries=new JSONArray();
        for(OfflineQueue.Job j:queue.list())try{
            JSONObject o=new JSONObject();o.put("id",j.id);o.put("url",j.url);o.put("title",j.title);
            o.put("date",j.date);o.put("thumbnail",j.thumbnail);o.put("state",j.state);o.put("message",j.message);
            entries.put(o);
        }catch(Exception ignored){}
        context.getSharedPreferences(PREFS,Context.MODE_PRIVATE).edit().putString(DATA,entries.toString()).commit();
        notifyChanged();
    }
    static synchronized boolean add(Context c,OfflineQueue.Job job){load(c);boolean ok=queue.add(job);if(ok)save(c);return ok;}
    static synchronized OfflineQueue.Job claim(Context c){load(c);OfflineQueue.Job j=queue.claim();if(j!=null)save(c);return j;}
    static synchronized void complete(Context c,String id){load(c);queue.completed(id);save(c);}
    static synchronized void fail(Context c,String id,String message){load(c);queue.failed(id,message);save(c);}
    static synchronized boolean retry(Context c,String id){load(c);boolean ok=queue.retry(id);if(ok)save(c);return ok;}
    static synchronized boolean remove(Context c,String id){load(c);boolean ok=queue.remove(id);if(ok)save(c);return ok;}
    static synchronized List<OfflineQueue.Job> list(Context c){load(c);return queue.list();}
    static synchronized OfflineQueue.Job find(Context c,String id){load(c);OfflineQueue.Job j=queue.find(id);return j==null?null:j.copy();}
}
