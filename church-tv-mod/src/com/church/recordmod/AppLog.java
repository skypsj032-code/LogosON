package com.church.recordmod;

import android.content.Context;
import android.content.pm.PackageInfo;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.nio.charset.Charset;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;
import java.util.ArrayDeque;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Pattern;

/**
 * App-wide error log (5.26.114). Writes errors, crashes and key playback events to
 * files/logs/app.log (1 MB, plus one previous file) on a single background thread,
 * and builds one shareable text file for "오류 로그 보내기".
 * Only technical details are written: URL query strings/fragments are removed and
 * no account, cookie or token values are logged on purpose.
 */
public final class AppLog {
    private static final String TAG="LogosAppLog";
    private static final long MAX_BYTES=1024L*1024L;
    private static final int MAX_LINE=500;
    private static final Charset UTF8=Charset.forName("UTF-8");
    private static final Object FILE_LOCK=new Object();
    private static final Pattern URL_QUERY=Pattern.compile("((?:https?|rtmp|rtsp|content|file)://[^\\s?#\"'<>]+)[?#][^\\s\"'<>]*");
    private static final ExecutorService IO=Executors.newSingleThreadExecutor(r->{
        Thread t=new Thread(r,"LogosAppLog");
        t.setDaemon(true);
        return t;
    });
    private static volatile Context app;
    /** Recent info lines kept in memory only; flushed to file before a warning/error/crash. */
    private static final int RECENT_MAX=50;
    private static final ArrayDeque<String> RECENT=new ArrayDeque<>();

    private AppLog(){}

    /** Call once, as early as possible (LogosApp.onCreate). */
    public static void init(Context context){
        if(context==null)return;
        app=context.getApplicationContext();
        Thread.UncaughtExceptionHandler previous=Thread.getDefaultUncaughtExceptionHandler();
        if(!(previous instanceof CrashHandler))
            Thread.setDefaultUncaughtExceptionHandler(new CrashHandler(previous));
        i(TAG,"APP_START pid="+android.os.Process.myPid());
    }

    public static void e(String tag,String message){Log.e(tag,safe(String.valueOf(message)));enqueue('E',tag,message,null);}
    public static void e(String tag,String message,Throwable error){
        if(error!=null&&containsLive(stackText(error)))Log.e(tag,safe(String.valueOf(message))+"\n"+redactLive(stackText(error)));
        else Log.e(tag,safe(String.valueOf(message)),error);
        enqueue('E',tag,message,error);
    }
    public static void w(String tag,String message){Log.w(tag,safe(String.valueOf(message)));enqueue('W',tag,message,null);}
    public static void w(String tag,String message,Throwable error){
        if(error!=null&&containsLive(stackText(error)))Log.w(tag,safe(String.valueOf(message))+"\n"+redactLive(stackText(error)));
        else Log.w(tag,safe(String.valueOf(message)),error);
        enqueue('W',tag,message,error);
    }
    public static void w(String tag,Throwable error){
        if(error!=null&&containsLive(stackText(error)))Log.w(tag,redactLive(stackText(error)));
        else Log.w(tag,error);
        enqueue('W',tag,"",error);
    }
    public static String focusName(int change){
        switch(change){
            case 1:return "GAIN";
            case 2:return "GAIN_TRANSIENT";
            case 3:return "GAIN_TRANSIENT_MAY_DUCK";
            case 4:return "GAIN_TRANSIENT_EXCLUSIVE";
            case 0:return "REQUEST_FAILED";
            case -1:return "LOSS";
            case -2:return "LOSS_TRANSIENT";
            case -3:return "LOSS_TRANSIENT_CAN_DUCK";
            default:return String.valueOf(change);
        }
    }
    public static void i(String tag,String message){
        Log.i(tag,safe(String.valueOf(message)));
        if(app==null)return;
        String line=format(System.currentTimeMillis(),'I',tag,Thread.currentThread().getName(),message,null);
        synchronized(RECENT){
            // Collapse consecutive repeats into a count instead of many lines.
            String last=RECENT.peekLast();
            if(last!=null&&sameBody(last,line)){
                RECENT.pollLast();
                RECENT.addLast(withCount(last));
            }else{
                RECENT.addLast(line);
                while(RECENT.size()>RECENT_MAX)RECENT.pollFirst();
            }
        }
    }

    private static boolean sameBody(String a,String b){
        return body(a).equals(body(b));
    }
    private static String body(String line){
        // Drop "MM-dd HH:mm:ss L/Tag" prefix (and optional [thread]) for repeat comparison.
        String text=line.replaceFirst("^\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2} [EWIF]/\\S+( \\[[^]]*\\])? ","");
        return text.replaceFirst(" \\(x\\d+\\)\\n?$","");
    }
    private static String shortTag(String tag){
        if(tag==null)return "?";
        return tag.startsWith("Logosbox")?tag.substring(8):tag;
    }
    private static String withCount(String line){
        java.util.regex.Matcher m=java.util.regex.Pattern.compile(" \\(x(\\d+)\\)\\n?$").matcher(line);
        if(m.find()){
            int n=Integer.parseInt(m.group(1))+1;
            return line.substring(0,m.start())+" (x"+n+")\n";
        }
        return line.replaceFirst("\\n?$","")+" (x2)\n";
    }

    /** Moves buffered info lines into the file (context for the warning/error that follows). */
    /** Copy of the buffered info lines (kept for later warning/error context). */
    private static String snapshotRecent(){
        synchronized(RECENT){
            if(RECENT.isEmpty())return "";
            StringBuilder out=new StringBuilder();
            for(String line:RECENT)out.append(line);
            return out.toString();
        }
    }

    private static String drainRecent(){
        synchronized(RECENT){
            if(RECENT.isEmpty())return "";
            StringBuilder out=new StringBuilder();
            for(String line:RECENT)out.append(line);
            RECENT.clear();
            return out.toString();
        }
    }

    private static void enqueue(char level,String tag,String message,Throwable error){
        if(app==null)return;
        final long time=System.currentTimeMillis();
        final String thread=Thread.currentThread().getName();
        final String context=drainRecent();
        try{IO.execute(()->append(context+format(time,level,tag,thread,message,error)));}
        catch(Exception ignored){}
    }

    private static String format(long time,char level,String tag,String thread,String message,Throwable error){
        SimpleDateFormat stamp=new SimpleDateFormat("MM-dd HH:mm:ss",Locale.US);
        stamp.setTimeZone(TimeZone.getTimeZone("Asia/Seoul"));
        StringBuilder line=new StringBuilder(160);
        line.append(stamp.format(new Date(time))).append(' ').append(level).append('/')
            .append(shortTag(tag));
        if(thread!=null&&!"main".equals(thread))line.append(" [").append(thread).append(']');
        line.append(' ');
        String text=sanitize(message);
        if(text.length()>MAX_LINE)text=text.substring(0,MAX_LINE)+"…";
        line.append(text).append('\n');
        if(error!=null){
            StringWriter trace=new StringWriter();
            try{error.printStackTrace(new PrintWriter(trace));}catch(Exception ignored){}
            String stack=trimStack(sanitize(trace.toString()));
            if(stack.length()>MAX_LINE*4)stack=stack.substring(0,MAX_LINE*4)+"…\n";
            line.append(stack);
            if(!stack.endsWith("\n"))line.append('\n');
        }
        return line.toString();
    }

    /** Keeps the exception line, cause lines and this app's frames; drops library frames. */
    static String trimStack(String stack){
        StringBuilder out=new StringBuilder();
        int kept=0,skipped=0;
        for(String line:stack.split("\n")){
            String trimmed=line.trim();
            boolean keep=!trimmed.startsWith("at ")
                ||trimmed.contains("com.church.recordmod");
            if(keep&&kept<40){
                if(skipped>0){out.append("\t... ").append(skipped).append(" frames\n");skipped=0;}
                out.append(line).append('\n');kept++;
            }else skipped++;
        }
        if(skipped>0)out.append("\t... ").append(skipped).append(" frames\n");
        return out.toString();
    }

    // Runtime-only redaction values; never written to storage.
    private static final java.util.concurrent.CopyOnWriteArraySet<String> LIVE_HOSTS=new java.util.concurrent.CopyOnWriteArraySet<>();
    private static final java.util.concurrent.CopyOnWriteArraySet<String> HIDDEN_SECRETS=new java.util.concurrent.CopyOnWriteArraySet<>();

    public static void hideLiveHost(String host){
        if(host!=null&&!host.isEmpty())LIVE_HOSTS.add(host.toLowerCase(Locale.ROOT));
    }
    public static void hideSecret(String secret){
        if(secret!=null&&!secret.isEmpty())HIDDEN_SECRETS.add(secret);
    }
    private static String safe(String message){return redactLive(message);}
    private static boolean containsLive(String text){
        return text!=null&&!text.equals(redactLive(text));
    }
    private static String stackText(Throwable error){
        StringWriter trace=new StringWriter();
        try{error.printStackTrace(new PrintWriter(trace));}catch(Exception ignored){}
        return trace.toString();
    }
    public static String redactLive(String input){
        if(input==null)return "";
        if(LIVE_HOSTS.isEmpty()&&HIDDEN_SECRETS.isEmpty())return input;
        String out=input;
        for(String secret:HIDDEN_SECRETS){
            if(secret.length()>0)out=out.replace(secret,"[삭제]");
        }
        for(String host:LIVE_HOSTS){
            if(!out.toLowerCase(Locale.ROOT).contains(host))continue;
            String h=Pattern.quote(host);
            Pattern p=Pattern.compile("(?:https?(?:://|%3A%2F%2F))[^\\s\"><]*?"+h+"[^\\s\"><]*|"+h+"(?:[:/?#][^\\s\"><]*)?",Pattern.CASE_INSENSITIVE);
            out=p.matcher(out).replaceAll("[삭제]");
        }
        return out;
    }

    /** Removes URL query strings/fragments (they may carry tokens). */
    static String sanitize(String message){
        if(message==null)return "";
        return redactLive(URL_QUERY.matcher(redactLive(message)).replaceAll("$1?…"));
    }

    private static File dir(Context context){return new File(context.getFilesDir(),"logs");}
    private static File current(Context context){return new File(dir(context),"app.log");}
    private static File previous(Context context){return new File(dir(context),"app.log.1");}

    private static void append(String text){
        Context context=app;
        if(context==null)return;
        synchronized(FILE_LOCK){
            try{
                File folder=dir(context);
                if(!folder.isDirectory()&&!folder.mkdirs())return;
                File file=current(context);
                if(file.length()>MAX_BYTES){
                    File old=previous(context);
                    if(old.exists())old.delete();
                    file.renameTo(old);
                }
                OutputStream out=new FileOutputStream(file,true);
                try{out.write(text.getBytes(UTF8));}finally{out.close();}
            }catch(Exception error){
                Log.w(TAG,"log write failed",error);
            }
        }
    }

    private static final class CrashHandler implements Thread.UncaughtExceptionHandler{
        private final Thread.UncaughtExceptionHandler previous;
        CrashHandler(Thread.UncaughtExceptionHandler previous){this.previous=previous;}
        @Override public void uncaughtException(Thread thread,Throwable error){
            try{
                // The process is about to die: write synchronously.
                append(drainRecent()+format(System.currentTimeMillis(),'F',"CRASH",thread.getName(),
                    "Uncaught exception on thread "+thread.getName(),error));
            }catch(Throwable ignored){}
            if(previous!=null)previous.uncaughtException(thread,error);
            else{
                android.os.Process.killProcess(android.os.Process.myPid());
                System.exit(10);
            }
        }
    }

    public interface ExportCallback{void onExport(File file,String error);}

    /** Builds cache/shared_logs/logosbox-error-log.txt off the UI thread; callback on main. */
    public static void export(Context context,ExportCallback callback){
        final Context appContext=context.getApplicationContext();
        if(app==null)app=appContext;
        final Handler main=new Handler(Looper.getMainLooper());
        IO.execute(()->{
            File result=null;String problem=null;
            synchronized(FILE_LOCK){
                try{
                    File folder=AppLogProvider.exportDir(appContext);
                    if(!folder.isDirectory()&&!folder.mkdirs())throw new java.io.IOException("export folder");
                    File out=AppLogProvider.exportFile(appContext);
                    OutputStream stream=new FileOutputStream(out,false);
                    try{
                        stream.write(header(appContext).getBytes(UTF8));
                        boolean any=copy(previous(appContext),stream);
                        any|=copy(current(appContext),stream);
                        // 5.26.191: info lines (APP_START, playback/recording events) stay in
                        // the in-memory RECENT buffer until a warning/error flushes them.
                        // Append a snapshot (without draining) so exports include them
                        // even when no error was recorded.
                        String recent=snapshotRecent();
                        if(!recent.isEmpty()){
                            if(any)stream.write("\n".getBytes(UTF8));
                            stream.write("--- recent ---\n".getBytes(UTF8));
                            stream.write(recent.getBytes(UTF8));
                            any=true;
                        }
                        // 5.26.197: recent logcat of this process (native media/player logs).
                        String logcat=processLogcat();
                        if(!logcat.isEmpty()){
                            stream.write("\n--- process logcat (recent) ---\n".getBytes(UTF8));
                            stream.write(logcat.getBytes(UTF8));
                            any=true;
                        }
                        if(!any)stream.write("(기록된 오류가 없어요)\n".getBytes(UTF8));
                    }finally{stream.close();}
                    result=out;
                }catch(Exception error){
                    problem=error.getClass().getSimpleName();
                    Log.w(TAG,"log export failed",error);
                }
            }
            final File done=result;final String failed=problem;
            main.post(()->callback.onExport(done,failed));
        });
    }

    private static final Pattern SECRET=Pattern.compile(
        "(?i)(authorization|bearer|token|password|passwd|apikey|api[_-]?key|secret|cookie)([^\\s:=]*\\s*[:=]?\\s*)(\\S+)");

    /** 5.26.197: this process's recent logcat, capped at 64 KB, secrets redacted; empty on any failure. */
    static String processLogcat(){
        Process process=null;
        try{
            process=new ProcessBuilder("logcat","-d","--pid="+android.os.Process.myPid(),"-v","threadtime","-t","600")
                .redirectErrorStream(true).start();
            final Process running=process;
            final java.io.ByteArrayOutputStream buffer=new java.io.ByteArrayOutputStream();
            Thread reader=new Thread(()->{
                try(InputStream in=running.getInputStream()){
                    byte[] chunk=new byte[8192];
                    int n;
                    while((n=in.read(chunk))>=0){
                        synchronized(buffer){
                            buffer.write(chunk,0,n);
                            // Keep the newest 64 KB.
                            if(buffer.size()>2*64*1024){
                                byte[] all=buffer.toByteArray();
                                buffer.reset();
                                buffer.write(all,all.length-64*1024,64*1024);
                            }
                        }
                    }
                }catch(Exception ignored){}
            },"LogosAppLogcat");
            reader.setDaemon(true);
            reader.start();
            if(!process.waitFor(1500,java.util.concurrent.TimeUnit.MILLISECONDS)){
                process.destroy();
            }
            reader.join(500);
            byte[] all;
            synchronized(buffer){all=buffer.toByteArray();}
            if(all.length>64*1024)all=java.util.Arrays.copyOfRange(all,all.length-64*1024,all.length);
            String text=sanitize(new String(all,UTF8));
            return SECRET.matcher(text).replaceAll("$1$2[redacted]");
        }catch(Throwable ignored){
            return "";
        }finally{
            if(process!=null)try{process.destroy();}catch(Exception ignored){}
        }
    }

    public static void clear(Context context,Runnable done){
        final Context appContext=context.getApplicationContext();
        final Handler main=new Handler(Looper.getMainLooper());
        IO.execute(()->{
            synchronized(FILE_LOCK){
                current(appContext).delete();
                previous(appContext).delete();
                AppLogProvider.exportFile(appContext).delete();
            }
            if(done!=null)main.post(done);
        });
    }

    private static boolean copy(File file,OutputStream out)throws java.io.IOException{
        if(!file.isFile()||file.length()==0)return false;
        if(!LIVE_HOSTS.isEmpty()||!HIDDEN_SECRETS.isEmpty()){
            try(java.io.BufferedReader reader=new java.io.BufferedReader(
                    new java.io.InputStreamReader(new FileInputStream(file),UTF8))){
                String line;
                while((line=reader.readLine())!=null){
                    out.write((redactLive(line)+"\n").getBytes(UTF8));
                }
            }
            return true;
        }
        InputStream in=new FileInputStream(file);
        try{
            byte[] buffer=new byte[16384];
            int n;
            while((n=in.read(buffer))>0)out.write(buffer,0,n);
        }finally{in.close();}
        return true;
    }

    static String header(Context context){
        String version="?";long code=0;
        try{
            PackageInfo info=context.getPackageManager().getPackageInfo(context.getPackageName(),0);
            version=info.versionName;
            code=Build.VERSION.SDK_INT>=28?info.getLongVersionCode():info.versionCode;
        }catch(Exception ignored){}
        SimpleDateFormat stamp=new SimpleDateFormat("yyyy-MM-dd HH:mm:ss Z",Locale.US);
        stamp.setTimeZone(TimeZone.getTimeZone("Asia/Seoul"));
        return "로고스박스 "+version+" ("+code+") · "+Build.MANUFACTURER+" "+Build.MODEL
            +" · Android "+Build.VERSION.RELEASE+" · "+stamp.format(new Date())+"\n\n";
    }
}
