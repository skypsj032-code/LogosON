package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.DialogInterface;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Build;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.core.view.ViewCompat;

/**
 * Clean, accessible, Apple-inspired Android style; NOT an iOS imitation.
 * Native Android widgets, notification controls, and accessibility remain.
 */
public final class AppleStyle {
    public static final String THEME_MODE="appearance_theme";
    public static int CANVAS,SURFACE,INK,SECONDARY,TERTIARY,SEPARATOR,ACCENT,SOFT_RED,GREEN,GUIDE_ON_CANVAS;
    public static int CONTROL,CONTROL_BORDER;
    private static boolean darkMode;
    static { usePalette(false); }
    private AppleStyle(){}
    private static void usePalette(boolean dark){
        ThemePalette p=ThemePalette.forDark(dark);
        CANVAS=p.canvas;SURFACE=p.surface;INK=p.ink;SECONDARY=p.secondary;
        TERTIARY=p.tertiary;SEPARATOR=p.separator;ACCENT=p.accent;
        SOFT_RED=p.softRed;GREEN=p.green;GUIDE_ON_CANVAS=p.guideOnCanvas;
        CONTROL=p.control;CONTROL_BORDER=p.controlBorder;
        darkMode=dark;
    }
    public static boolean usesDarkMode(Context c){
        boolean systemNight=(c.getResources().getConfiguration().uiMode &
            Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES;
        return ThemePolicy.resolveDark(AppSettings.get(c,THEME_MODE,"system"),systemNight);
    }
    /** Call before super.onCreate so dialogs use the same light/dark theme. */
    public static boolean prepare(Activity activity){
        boolean dark=usesDarkMode(activity);
        int ivory=activity.getResources().getIdentifier("LogosIvoryTheme","style",activity.getPackageName());
        activity.setTheme(dark?android.R.style.Theme_Material_NoActionBar:
            ivory!=0?ivory:android.R.style.Theme_Material_Light_NoActionBar);
        usePalette(dark);
        return dark;
    }
    /** Refresh a previously visible screen after a theme choice elsewhere. */
    public static boolean refreshIfChanged(Activity activity,boolean renderedDark){
        if(usesDarkMode(activity)==renderedDark)return false;
        activity.recreate();return true;
    }
    /** Heading for screen titles; ViewCompat backports below API 28. */
    public static void accessibilityHeading(View view){
        ViewCompat.setAccessibilityHeading(view,true);
    }
    public static int dp(Context c,float value){
        return (int)(value*c.getResources().getDisplayMetrics().density+0.5f);
    }
    public static GradientDrawable rounded(Context c,int color,float radiusDp){
        GradientDrawable bg=new GradientDrawable();
        bg.setColor(color);
        bg.setCornerRadius(dp(c,radiusDp));
        return bg;
    }
    public static GradientDrawable bordered(Context c,int color,float radiusDp){
        GradientDrawable bg=rounded(c,color,radiusDp);
        bg.setStroke(dp(c,1),SEPARATOR);
        return bg;
    }
    public static void window(Activity activity){
        syncSystemSplash(activity);
        applySystemBars(activity);
        activity.getWindow().getDecorView().post(()->edgeToEdge(activity,false));
    }
    /** Pad content below system bars. Fullscreen and picture-in-picture clear it. */
    static void edgeToEdge(Activity activity,boolean fullscreen){
        View content=activity.findViewById(android.R.id.content);
        if(content==null)return;
        if(fullscreen||Build.VERSION.SDK_INT<35){
            content.setOnApplyWindowInsetsListener(null);
            content.setPadding(0,0,0,0);
            return;
        }
        content.setOnApplyWindowInsetsListener((view,insets)->{
            android.graphics.Insets bars=insets.getInsets(
                android.view.WindowInsets.Type.systemBars()|android.view.WindowInsets.Type.displayCutout());
            view.setPadding(bars.left,bars.top,bars.right,bars.bottom);
            return insets;
        });
        content.requestApplyInsets();
    }
    static void applySystemBars(Activity activity){
        activity.getWindow().setStatusBarColor(Build.VERSION.SDK_INT<23?0xff20232b:CANVAS);
        activity.getWindow().setNavigationBarColor(Build.VERSION.SDK_INT<26?0xff20232b:SURFACE);
        View decor=activity.getWindow().getDecorView();
        if(Build.VERSION.SDK_INT>=30){
            android.view.WindowInsetsController controller=decor.getWindowInsetsController();
            if(controller!=null){
                int mask=android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS|
                    android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                controller.setSystemBarsAppearance(darkMode?0:mask,mask);
                return;
            }
        }
        if(Build.VERSION.SDK_INT>=23){
            int flags=decor.getSystemUiVisibility();
            if(darkMode)flags&=~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            else flags|=View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if(Build.VERSION.SDK_INT>=26){
                if(darkMode)flags&=~View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                else flags|=View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            }
            decor.setSystemUiVisibility(flags);
        }
    }
    /** Keep the next Android 12+ starting window aligned with the saved choice. */
    private static void syncSystemSplash(Activity activity){
        if(Build.VERSION.SDK_INT<31)return;
        String mode=AppSettings.get(activity,THEME_MODE,"system");
        String style=SplashAppearance.systemTheme(mode);
        int id=activity.getResources().getIdentifier(style,"style",activity.getPackageName());
        if(id==0)return;
        try{activity.getSplashScreen().setSplashScreenTheme(id);}
        catch(RuntimeException error){AppLog.w("LogosboxSplash","Could not update starting theme",error);}
    }
    public static TextView label(Context c,String title,int sp,int color,boolean bold){
        TextView text=new TextView(c);
        text.setText(title);
        text.setTextSize(sp);
        text.setTextColor(color);
        text.setIncludeFontPadding(true);
        if(bold)text.setTypeface(Typeface.create("sans-serif-medium",Typeface.NORMAL));
        else text.setTypeface(Typeface.create("sans-serif",Typeface.NORMAL));
        return text;
    }
    /** File option dialogs: one centered line, ellipsis in the middle. */
    public static TextView fileDialogTitle(Context c,String title){
        TextView text=label(c,title,16,INK,true);
        text.setGravity(Gravity.CENTER_HORIZONTAL);
        text.setMaxLines(1);
        text.setEllipsize(TextUtils.TruncateAt.MIDDLE);
        return text;
    }
    public static AlertDialog.Builder fileOptionsBuilder(Activity activity,String title){
        LinearLayout wrap=new LinearLayout(activity);
        wrap.setOrientation(LinearLayout.VERTICAL);
        wrap.setPadding(dp(activity,20),dp(activity,24),dp(activity,20),dp(activity,4));
        wrap.addView(fileDialogTitle(activity,title));
        return new AlertDialog.Builder(activity).setCustomTitle(wrap);
    }
    public static void styleFileOptionsDialog(AlertDialog dialog,Activity activity){
        if(dialog.getWindow()!=null)
            dialog.getWindow().setBackgroundDrawable(rounded(activity,SURFACE,16));
    }
    public static AlertDialog showFileOptions(Activity activity,String title,String[] items,
                                              DialogInterface.OnClickListener listener){
        AlertDialog dialog=fileOptionsBuilder(activity,title)
            .setItems(items,listener)
            .setNegativeButton("닫기",null)
            .create();
        styleFileOptionsDialog(dialog,activity);
        dialog.show();
        return dialog;
    }
    /** Filled secondary actions on home cards and search rows. */
    public static void secondaryButton(Button button){
        Context context=button.getContext();
        quietAction(button,true);
        button.setMinHeight(dp(context,48));
        button.setMinimumHeight(dp(context,48));
    }
    static int primaryFill(){return darkMode?ThemePalette.BRAND:ThemePalette.LIGHT_ACCENT;}
    static int accentSurface(){return darkMode?CONTROL:0xffe7ecfb;}
    static android.graphics.drawable.Drawable buttonBackground(Context c,boolean primary){
        GradientDrawable shape=rounded(c,primary?primaryFill():CONTROL,16);
        if(!primary)shape.setStroke(dp(c,1),CONTROL_BORDER);
        return new RippleDrawable(ColorStateList.valueOf(
            primary||darkMode?Color.argb(46,255,255,255):Color.argb(24,20,45,75)),
            shape,null);
    }
    static ColorStateList buttonText(boolean primary){
        return new ColorStateList(
            new int[][]{new int[]{-android.R.attr.state_enabled},new int[]{}},
            new int[]{primary?Color.argb(130,255,255,255):TERTIARY,primary?Color.WHITE:INK});
    }
    public static Button button(Context c,String label,boolean primary){
        Button button=new Button(c);
        button.setText(label);
        button.setAllCaps(false);
        button.setTextSize(14);
        button.setTextColor(buttonText(primary));
        button.setTypeface(Typeface.create("sans-serif-medium",Typeface.NORMAL));
        button.setMinHeight(dp(c,48));
        button.setMinimumHeight(dp(c,48));
        button.setPadding(dp(c,11),0,dp(c,11),0);
        button.setBackground(buttonBackground(c,primary));
        button.setStateListAnimator(null);
        button.setElevation(0);
        return button;
    }
    public static void accent(Button b,boolean primary){
        Context c=b.getContext();
        b.setTextColor(buttonText(primary));
        b.setBackground(buttonBackground(c,primary));
        b.setStateListAnimator(null);
        b.setElevation(0);
    }
    static void quietAction(View action,boolean filled){
        Context context=action.getContext();
        GradientDrawable mask=rounded(context,Color.WHITE,16);
        action.setBackground(new RippleDrawable(
            ColorStateList.valueOf(darkMode?0x2effffff:0x1a142d4b),
            filled?rounded(context,CANVAS,16):null,mask));
    }
    static View screenHeader(Activity activity,String title){
        return screenHeader(activity,title,null,null);
    }
    static View screenHeader(Activity activity,String title,View trailing){
        return screenHeader(activity,title,trailing,null);
    }
    static View screenHeader(Activity activity,String title,View trailing,Runnable backAction){
        FrameLayout header=new FrameLayout(activity);
        TextView heading=label(activity,title,18,INK,true);
        heading.setGravity(Gravity.CENTER);
        heading.setMinHeight(dp(activity,48));
        FrameLayout.LayoutParams centered=new FrameLayout.LayoutParams(-1,-2,Gravity.CENTER);
        centered.setMarginStart(dp(activity,52));
        centered.setMarginEnd(dp(activity,52));
        header.addView(heading,centered);
        View back=LogosIcons.button(activity,LogosIcons.Icon.BACK,"뒤로");
        quietAction(back,false);
        back.setOnClickListener(v->{
            if(backAction!=null)backAction.run();
            else LogosNavigation.backOrHome(activity);
        });
        header.addView(back,new FrameLayout.LayoutParams(dp(activity,48),dp(activity,48),
            Gravity.START|Gravity.CENTER_VERTICAL));
        if(trailing!=null){
            quietAction(trailing,false);
            header.addView(trailing,new FrameLayout.LayoutParams(dp(activity,48),dp(activity,48),
                Gravity.END|Gravity.CENTER_VERTICAL));
        }
        return header;
    }
    interface StepAction { void changed(int index); }
    static final class Stepper extends LinearLayout {
        private final View minus,plus;
        private final TextView value;
        private final String[] choices;
        private int selected;

        Stepper(Context context,String description,String[] choices,int selected,StepAction action){
            super(context);
            this.choices=choices;
            setGravity(Gravity.CENTER_VERTICAL);
            minus=LogosIcons.button(context,LogosIcons.Icon.MINUS,description+" 줄이기");
            plus=LogosIcons.button(context,LogosIcons.Icon.PLUS,description+" 늘리기");
            quietAction(minus,false);
            quietAction(plus,false);
            value=label(context,"",13,INK,true);
            value.setGravity(Gravity.CENTER);
            value.setMinWidth(dp(context,48));
            value.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
            addView(minus,new LayoutParams(dp(context,48),dp(context,48)));
            addView(value,new LayoutParams(-2,-2));
            addView(plus,new LayoutParams(dp(context,48),dp(context,48)));
            setStep(selected);
            minus.setOnClickListener(v->{
                setStep(this.selected-1);
                action.changed(this.selected);
            });
            plus.setOnClickListener(v->{
                setStep(this.selected+1);
                action.changed(this.selected);
            });
        }
        void setStep(int index){
            selected=index;
            value.setText(choices[selected]);
            minus.setEnabled(selected>0);
            plus.setEnabled(selected<choices.length-1);
        }
    }
    static void segmentBar(LinearLayout bar){
        Context context=bar.getContext();
        bar.setPadding(dp(context,3),dp(context,3),dp(context,3),dp(context,3));
        bar.setBackground(rounded(context,accentSurface(),13));
    }
    static Button segment(LinearLayout bar,String title,boolean selected){
        Context context=bar.getContext();
        Button choice=button(context,title,false);
        choice.setTextSize(14);
        choice.setTextColor(selected?INK:SECONDARY);
        choice.setSelected(selected);
        choice.setGravity(Gravity.CENTER);
        choice.setMinWidth(0);
        choice.setMinimumWidth(0);
        choice.setMinimumHeight(dp(context,48));
        choice.setPadding(dp(context,4),dp(context,5),dp(context,4),dp(context,5));
        GradientDrawable shape=rounded(context,SURFACE,10);
        choice.setBackground(new RippleDrawable(ColorStateList.valueOf(
            darkMode?0x2effffff:0x1a142d4b),selected?shape:null,shape));
        bar.addView(choice,new LinearLayout.LayoutParams(0,-2,1));
        return choice;
    }
    public static ColorStateList switchThumb(){
        return new ColorStateList(
            new int[][]{new int[]{android.R.attr.state_checked},new int[]{}},
            new int[]{Color.WHITE,Color.WHITE});
    }
    public static ColorStateList switchTrack(){
        return new ColorStateList(
            new int[][]{new int[]{android.R.attr.state_checked},new int[]{}},
            new int[]{primaryFill(),darkMode?Color.rgb(92,101,115):Color.rgb(161,173,192)});
    }
}

