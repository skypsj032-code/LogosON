package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.widget.Toast;

public final class RecordingDiscardActivity extends Activity {
    static final String LABEL="저장 없이 취소";

    @Override protected void onCreate(Bundle state){
        setTheme(AppleStyle.usesDarkMode(this)?android.R.style.Theme_Material_Dialog_NoActionBar:
            android.R.style.Theme_Material_Light_Dialog_NoActionBar);
        super.onCreate(state);
        if(!confirm(this,getIntent().getLongExtra(RecordingService.EXTRA_CAPTURE_TOKEN,0),this::finish))
            finish();
    }

    static PendingIntent confirmationAction(Context context,long token){
        Intent intent=new Intent(context,RecordingDiscardActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            .setData(Uri.parse("logosbox:discard-recording:"+token))
            .putExtra(RecordingService.EXTRA_CAPTURE_TOKEN,token);
        int flags=Build.VERSION.SDK_INT>=23?PendingIntent.FLAG_IMMUTABLE:0;
        return PendingIntent.getActivity(context,99,intent,flags);
    }

    static void confirm(Activity activity,long token){confirm(activity,token,null);}
    private static boolean confirm(Activity activity,long token,Runnable dismissed){
        if(!available(activity,token))return false;
        String mode=RecordingService.recordingAudioNow?"녹음":"녹화";
        AlertDialog dialog=AppleStyle.dialogBuilder(activity,RecordingService.recordingAudioNow?"녹음을 취소할까요?":"녹화를 취소할까요?")
            .setMessage("지금까지 "+mode+"한 내용이 지워져요.")
            .setNegativeButton("계속 "+mode,null)
            .setPositiveButton(LABEL,(d,w)->request(activity,token,true))
            .create();
        if(dismissed!=null)dialog.setOnDismissListener(d->dismissed.run());
        dialog.show();
        return true;
    }

    static boolean request(Context context,long token,boolean discard){
        if(!available(context,token))return false;
        context.startService(new Intent(context,RecordingService.class)
            .setAction(discard?RecordingService.ACTION_DISCARD:RecordingService.ACTION_STOP)
            .putExtra(RecordingService.EXTRA_CAPTURE_TOKEN,token));
        return true;
    }

    private static boolean available(Context context,long token){
        if(token!=0&&token==RecordingService.captureToken()&&RecordingService.activeNow&&!RecordingService.finishingNow)
            return true;
        Toast.makeText(context,"이미 녹화·녹음이 끝났거나 마무리 중이에요.",Toast.LENGTH_SHORT).show();
        return false;
    }
}
