package com.church.recordmod;

import android.content.ComponentName;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import java.util.Arrays;
import java.util.List;

/** Change the real launcher's alias, not an inert settings image. */
public final class LauncherIconManager {
    public static final String RECORD="record";
    public static final String ORIGINAL="original";
    private static final String REC_ALIAS="com.church.recordmod.IconRecord";
    private static final String OLD_ALIAS="com.church.recordmod.IconOriginal";
    private LauncherIconManager(){}

    public static String selected(Context context){
        return AppSettings.get(context,AppSettings.ICON_STYLE,RECORD);
    }
    public static void ensure(Context context){
        switchTo(context,selected(context),false);
    }
    public static boolean choose(Context context,String chosen){
        return switchTo(context,chosen,true);
    }
    private static boolean switchTo(Context context,String value,boolean save){
        if(!RECORD.equals(value)&&!ORIGINAL.equals(value))return false;
        android.util.Log.i("ChurchIcon","ICON_CHANGE_REQUEST "+value);
        PackageManager pm=context.getPackageManager();
        ComponentName rec=new ComponentName(context.getPackageName(),REC_ALIAS);
        ComponentName original=new ComponentName(context.getPackageName(),OLD_ALIAS);
        int on=PackageManager.COMPONENT_ENABLED_STATE_ENABLED;
        int off=PackageManager.COMPONENT_ENABLED_STATE_DISABLED;
        boolean marked=RECORD.equals(value);
        int recWanted=marked?on:off;
        int origWanted=marked?off:on;
        int recCurrent=pm.getComponentEnabledSetting(rec);
        int origCurrent=pm.getComponentEnabledSetting(original);
        // DEFAULT follows the manifest: recording alias enabled, original off.
        if(recCurrent==PackageManager.COMPONENT_ENABLED_STATE_DEFAULT)
            recCurrent=on;
        if(origCurrent==PackageManager.COMPONENT_ENABLED_STATE_DEFAULT)
            origCurrent=off;
        try{
            if(recCurrent!=recWanted || origCurrent!=origWanted){
                if(Build.VERSION.SDK_INT>=33){
                    List<PackageManager.ComponentEnabledSetting> changes=Arrays.asList(
                        new PackageManager.ComponentEnabledSetting(rec,recWanted,
                            PackageManager.DONT_KILL_APP),
                        new PackageManager.ComponentEnabledSetting(original,origWanted,
                            PackageManager.DONT_KILL_APP));
                    pm.setComponentEnabledSettings(changes);
                }else{
                    // Enable the target first, so there is never a moment
                    // with no application icon on the home launcher.
                    pm.setComponentEnabledSetting(marked?rec:original,on,
                        PackageManager.DONT_KILL_APP);
                    pm.setComponentEnabledSetting(marked?original:rec,off,
                        PackageManager.DONT_KILL_APP);
                }
            }
            android.util.Log.i("ChurchIcon","ICON_CHANGE_OK "+value+" saved="+save);
            if(save)AppSettings.prefs(context).edit()
                .putString(AppSettings.ICON_STYLE,value).apply();
            return true;
        }catch(Exception error){
            AppLog.e("ChurchIcon","Cannot change launcher icon",error);
            return false;
        }
    }
}
