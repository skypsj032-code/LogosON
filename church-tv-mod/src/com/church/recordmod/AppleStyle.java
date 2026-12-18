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
 * Clean, accessible, Sanctuary Editorial (Plan A) native Android style.
 * Native Android widgets, notification controls, and accessibility remain.
 */
public final class AppleStyle {
    public static final String THEME_MODE="appearance_theme";
    public static int CANVAS,SURFACE,SURFACE_MUTED,CARD_BORDER,INK,SECONDARY,TERTIARY,SEPARATOR;
    public static int ACCENT,PRIMARY_FILL,SOFT_RED,LIVE_DOT,GREEN,GUIDE_ON_CANVAS;
    public static int CONTROL,CONTROL_BORDER,ICON_TILE_BG,ICON_TILE_INK,SWITCH_OFF_TRACK;
    private static boolean darkMode;
    static { usePalette(false); }
    private AppleStyle(){}
    private static void usePalette(boolean dark){
        ThemePalette p=ThemePalette.forDark(dark);
        CANVAS=p.canvas;SURFACE=p.surface;SURFACE_MUTED=p.surfaceMuted;CARD_BORDER=p.cardBorder;
        INK=p.ink;SECONDARY=p.secondary;TERTIARY=p.tertiary;SEPARATOR=p.separator;
        ACCENT=p.accent;PRIMARY_FILL=p.primaryFill;SOFT_RED=p.softRed;LIVE_DOT=p.liveDot;
        GREEN=p.green;GUIDE_ON_CANVAS=p.guideOnCanvas;
        CONTROL=p.control;CONTROL_BORDER=p.controlBorder;
        ICON_TILE_BG=p.iconTileBg;ICON_TILE_INK=p.iconTileInk;SWITCH_OFF_TRACK=p.switchOffTrack;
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
        int plum=activity.getResources().getIdentifier("LogosPlumTheme","style",activity.getPackageName());
        activity.setTheme(dark?(plum!=0?plum:android.R.style.Theme_Material_NoActionBar):
            ivory!=0?ivory:android.R.style.Theme_Material_Light_NoActionBar);
        usePalette(dark);
        return dark;
    }
    /** Theme translucent dialog-host activities while inheriting Plan A alertDialogTheme and palette. */
    public static boolean prepareTranslucent(Activity activity){
        boolean dark=usesDarkMode(activity);
        int light=activity.getResources().getIdentifier("LogosTranslucentLight","style",activity.getPackageName());
        int darkTheme=activity.getResources().getIdentifier("LogosTranslucentDark","style",activity.getPackageName());
        activity.setTheme(dark?(darkTheme!=0?darkTheme:android.R.style.Theme_Material_Dialog_NoActionBar):
            (light!=0?light:android.R.style.Theme_Material_Light_Dialog_NoActionBar));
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
    /** Plan A geometry tokens: 18dp cards/dialogs, 14dp buttons/inputs, 12dp sub-cells, 999dp pills. */
    static final float CARD=18,BUTTON=14,INPUT=14,SUB_CARD=12,PILL=999;
    public static GradientDrawable rounded(Context c,int color,float radiusDp){
        GradientDrawable bg=new GradientDrawable();
        bg.setColor(color);
        bg.setCornerRadius(dp(c,radiusDp));
        // Every card surface gets a crisp 1dp border in both light and dark modes for clear cell separation.
        if(color==SURFACE)bg.setStroke(Math.max(1,dp(c,1)),CARD_BORDER);
        return bg;
    }
    static final int APRICOT=0,LAVENDER=1,MINT=2,BUTTER=3,SKY=4,ROSE=5;
    static int pastelKind(LogosIcons.Icon icon,String label){
        return 0;
    }
    static int pastelFill(int kind){return ICON_TILE_BG;}
    static int pastelInk(int kind){return ICON_TILE_INK;}

    public static GradientDrawable bordered(Context c,int color,float radiusDp){
        GradientDrawable bg=rounded(c,color,radiusDp);
        bg.setStroke(Math.max(1,dp(c,1)),CARD_BORDER);
        return bg;
    }
    static GradientDrawable cardBackground(Context c){
        return rounded(c,SURFACE,CARD);
    }
    static LinearLayout card(Context c){
        LinearLayout layout=new LinearLayout(c);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setBackground(cardBackground(c));
        layout.setClipToOutline(true);
        styleCardElevation(layout);
        return layout;
    }
    static GradientDrawable subCardBackground(Context c,float radiusDp){
        GradientDrawable bg=rounded(c,SURFACE_MUTED,radiusDp);
        bg.setStroke(Math.max(1,dp(c,1)),SEPARATOR);
        return bg;
    }
    static View divider(Context c){
        View line=new View(c);
        line.setBackgroundColor(SEPARATOR);
        return line;
    }
    static void addDivider(LinearLayout parent,int startMarginDp){
        Context c=parent.getContext();
        View line=divider(c);
        LinearLayout.LayoutParams params=new LinearLayout.LayoutParams(-1,Math.max(1,dp(c,1)));
        params.setMarginStart(dp(c,startMarginDp));
        parent.addView(line,params);
    }
    static void addVerticalDivider(LinearLayout parent,int verticalInsetDp){
        Context c=parent.getContext();
        View line=divider(c);
        LinearLayout.LayoutParams params=new LinearLayout.LayoutParams(Math.max(1,dp(c,1)),-1);
        int inset=dp(c,verticalInsetDp);
        params.topMargin=inset;
        params.bottomMargin=inset;
        parent.addView(line,params);
    }
    static TextView sectionLabel(Context c,String title){
        TextView text=label(c,title,13,SECONDARY,true);
        text.setLetterSpacing(0.03f);
        text.setPadding(dp(c,4),dp(c,18),dp(c,4),dp(c,7));
        accessibilityHeading(text);
        return text;
    }
    static LinearLayout.LayoutParams fullWidth(Context c,int topDp,int bottomDp){
        LinearLayout.LayoutParams params=new LinearLayout.LayoutParams(-1,-2);
        params.topMargin=dp(c,topDp);
        params.bottomMargin=dp(c,bottomDp);
        return params;
    }
    static void styleCardElevation(View view){
        view.setElevation(darkMode?0f:dp(view.getContext(),1.5f));
    }
    public static void window(Activity activity){
        syncSystemSplash(activity);
        applySystemBars(activity);
        LogosMotion.install(activity);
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
            android.graphics.Insets ime=insets.getInsets(android.view.WindowInsets.Type.ime());
            view.setPadding(bars.left,bars.top,bars.right,Math.max(bars.bottom,ime.bottom));
            return insets;
        });
        content.requestApplyInsets();
    }
    static void applySystemBars(Activity activity){
        activity.getWindow().setStatusBarColor(Build.VERSION.SDK_INT<23?0xff1c1917:CANVAS);
        activity.getWindow().setNavigationBarColor(Build.VERSION.SDK_INT<26?0xff1c1917:CANVAS);
        activity.getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(CANVAS));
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
    /** Loading animation instead of "불러오는 중" text; description is for screen readers only. */
    public static android.view.View spinner(Context c,String description){
        android.widget.ProgressBar bar=new android.widget.ProgressBar(c);
        bar.setContentDescription(description);
        bar.setAccessibilityLiveRegion(android.view.View.ACCESSIBILITY_LIVE_REGION_POLITE);
        android.widget.LinearLayout wrap=new android.widget.LinearLayout(c);
        wrap.setGravity(Gravity.CENTER);
        int pad=(int)(20*c.getResources().getDisplayMetrics().density);
        wrap.setPadding(0,pad,0,pad);
        int size=(int)(32*c.getResources().getDisplayMetrics().density);
        wrap.addView(bar,new android.widget.LinearLayout.LayoutParams(size,size));
        wrap.setLayoutParams(new android.widget.LinearLayout.LayoutParams(-1,-2));
        return wrap;
    }
    private static final java.util.WeakHashMap<android.view.View,android.animation.ObjectAnimator> PULSES=
        new java.util.WeakHashMap<>();
    /** Shimmer pulse for placeholder views while content loads. */
    public static void pulse(android.view.View view){
        stopPulse(view);
        android.animation.ObjectAnimator anim=android.animation.ObjectAnimator.ofFloat(view,"alpha",0.35f,1f);
        anim.setDuration(700);
        anim.setRepeatCount(android.animation.ValueAnimator.INFINITE);
        anim.setRepeatMode(android.animation.ValueAnimator.REVERSE);
        PULSES.put(view,anim);
        view.addOnAttachStateChangeListener(new android.view.View.OnAttachStateChangeListener(){
            @Override public void onViewAttachedToWindow(android.view.View v){
                if(PULSES.get(v)==anim&&!anim.isStarted())anim.start();
            }
            @Override public void onViewDetachedFromWindow(android.view.View v){
                anim.cancel();
                v.setAlpha(1f);
                v.removeOnAttachStateChangeListener(this);
                if(PULSES.get(v)==anim)PULSES.remove(v);
            }
        });
        if(view.isAttachedToWindow())anim.start();
    }
    /** Stop a shimmer pulse cleanly and restore opaque alpha. */
    public static void stopPulse(android.view.View view){
        if(view==null)return;
        android.animation.ObjectAnimator anim=PULSES.remove(view);
        if(anim!=null)anim.cancel();
        view.setAlpha(1f);
    }
    /** Centered status/empty/title text: full width so gravity actually centers. */
    public static TextView centerLabel(Context c,String title,int sp,int color,boolean bold){
        TextView text=label(c,title,sp,color,bold);
        text.setGravity(Gravity.CENTER);
        int pad=dp(c,16);
        text.setPadding(pad,text.getPaddingTop(),pad,text.getPaddingBottom());
        text.setLayoutParams(new LinearLayout.LayoutParams(-1,-2));
        return text;
    }
    /** Centers an existing status text in place (parent must give it full width). */
    public static void centerText(TextView text){
        text.setGravity(Gravity.CENTER);
        text.setLayoutParams(new LinearLayout.LayoutParams(-1,-2));
    }
    /** Button sized to its text, centered in its parent. */
    public static LinearLayout.LayoutParams wrapCenter(Context c,int top,int bottom){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-2,-2);
        p.gravity=Gravity.CENTER_HORIZONTAL;
        p.topMargin=dp(c,top);p.bottomMargin=dp(c,bottom);
        return p;
    }
    public static void rowButton(Button button){
        Context c=button.getContext();
        button.setBackground(new RippleDrawable(
            ColorStateList.valueOf(darkMode?0x2effffff:0x1a1c1917),null,rounded(c,Color.WHITE,0)));
        button.setElevation(0);
        button.setStateListAnimator(null);
        button.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
        button.setMinHeight(dp(c,52));
        button.setMinimumHeight(dp(c,52));
        button.setPadding(dp(c,16),dp(c,12),dp(c,16),dp(c,12));
    }
    /** Dialog builder with centered title, unified with file-option dialogs. */
    public static AlertDialog.Builder dialogBuilder(Activity activity,String title){
        return fileOptionsBuilder(activity,title);
    }
    private static Typeface pretendard;
    private static boolean pretendardTried;
    /** Pretendard (OFL, bundled res/font) with system fallback. */
    static Typeface font(Context c,boolean bold){
        if(!pretendardTried){
            pretendardTried=true;
            try{
                int id=c.getResources().getIdentifier("pretendard","font",c.getPackageName());
                if(id!=0&&android.os.Build.VERSION.SDK_INT>=26)
                    pretendard=c.getResources().getFont(id);
            }catch(Exception ignored){}
        }
        if(pretendard==null)
            return Typeface.create(bold?"sans-serif":"sans-serif-medium",bold?Typeface.BOLD:Typeface.NORMAL);
        return Typeface.create(pretendard,bold?Typeface.BOLD:Typeface.NORMAL);
    }
    public static TextView label(Context c,String title,int sp,int color,boolean bold){
        TextView text=new TextView(c);
        text.setText(title);
        text.setTextSize(sp);
        text.setLineSpacing(0,1.2f);
        text.setTextColor(color);
        text.setIncludeFontPadding(true);
        text.setTypeface(font(c,bold));
        text.setLetterSpacing(-0.01f);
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
        if(dialog.getWindow()!=null){
            int inset=dp(activity,16);
            dialog.getWindow().setBackgroundDrawable(new android.graphics.drawable.InsetDrawable(
                cardBackground(activity),inset,inset,inset,inset));
        }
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
        Context c=button.getContext();
        GradientDrawable face=rounded(c,SURFACE_MUTED,BUTTON);
        face.setStroke(Math.max(1,dp(c,1)),CARD_BORDER);
        button.setBackground(pressable(c,face));
        button.setTextColor(buttonText(false));
        button.setStateListAnimator(null);
        button.setElevation(0);
        button.setMinHeight(dp(c,44));
        button.setMinimumHeight(dp(c,44));
    }
    static int primaryFill(){return PRIMARY_FILL;}
    static int accentSurface(){return SOFT_RED;}
    static final int RECORD_RED=0xffd83350,RECORD_RED_END=0xffc62343;
    static boolean isDark(){return darkMode;}
    static int ink2(){return SECONDARY;}
    static int onAccent(){return Color.WHITE;}
    static int liveDot(){return LIVE_DOT;}
    static int subtleFill(){return SURFACE_MUTED;}
    static boolean canBlur(){return Build.VERSION.SDK_INT>=31;}
    static int glassFill(){
        if(darkMode)return canBlur()?0xd9221f1c:0xf2221f1c;
        return canBlur()?0xebffffff:0xf7ffffff;
    }
    static GradientDrawable glass(Context c,float radiusDp){
        GradientDrawable bg=rounded(c,glassFill(),radiusDp);
        bg.setStroke(Math.max(1,dp(c,1)),CARD_BORDER);
        return bg;
    }
    static android.graphics.drawable.Drawable pressable(Context c,GradientDrawable face){
        return new RippleDrawable(ColorStateList.valueOf(darkMode?0x2effffff:0x1a1c1917),face,null);
    }
    /** Rounded pill: fill + text color, ripple kept; adds separator stroke on muted fills. */
    static void pill(Button b,int fill,int text){
        Context c=b.getContext();
        GradientDrawable face=rounded(c,fill,PILL);
        if(fill==SURFACE_MUTED||fill==CONTROL)face.setStroke(Math.max(1,dp(c,1)),SEPARATOR);
        b.setBackground(pressable(c,face));
        b.setTextColor(text);
        b.setStateListAnimator(null);
        pressScale(b);
    }
    static void recordPill(Button b){
        Context c=b.getContext();
        GradientDrawable face=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
            new int[]{RECORD_RED,RECORD_RED_END});
        face.setCornerRadius(dp(c,PILL));
        b.setBackground(pressable(c,face));
        b.setTextColor(Color.WHITE);
        b.setStateListAnimator(null);
        pressScale(b);
    }
    static boolean animationsOff(Context c){
        try{
            return android.provider.Settings.Global.getFloat(c.getContentResolver(),
                android.provider.Settings.Global.ANIMATOR_DURATION_SCALE,1f)==0f;
        }catch(Exception ignored){return false;}
    }
    /** 100ms press feedback (scale 0.96); keeps the view's own click/touch handling. */
    @android.annotation.SuppressLint("ClickableViewAccessibility")
    static void pressScale(View v){
        if(animationsOff(v.getContext()))return;
        v.setOnTouchListener((view,event)->{
            int action=event.getActionMasked();
            if(action==android.view.MotionEvent.ACTION_DOWN)
                view.animate().scaleX(.96f).scaleY(.96f).setDuration(100).start();
            else if(action==android.view.MotionEvent.ACTION_UP||action==android.view.MotionEvent.ACTION_CANCEL)
                view.animate().scaleX(1f).scaleY(1f).setDuration(100).start();
            return false;
        });
    }
    /** Circular icon button (visual size inside a 48dp+ touch target). */
    static android.widget.ImageButton circleIcon(Context c,LogosIcons.Icon icon,String description,
                                                 int fill,int tint){
        android.widget.ImageButton b=LogosIcons.button(c,icon,description);
        GradientDrawable face=new GradientDrawable();
        face.setShape(GradientDrawable.OVAL);
        face.setColor(fill);
        if(fill==SURFACE||fill==SURFACE_MUTED||fill==CONTROL)
            face.setStroke(Math.max(1,dp(c,1)),CARD_BORDER);
        b.setBackground(pressable(c,face));
        b.setImageTintList(ColorStateList.valueOf(tint));
        pressScale(b);
        return b;
    }
    static int softAccentBorder(){
        return (ACCENT&0x00ffffff)|(darkMode?0x59000000:0x40000000);
    }
    static GradientDrawable softAccentBackground(Context c,float radiusDp){
        GradientDrawable bg=rounded(c,SOFT_RED,radiusDp);
        bg.setStroke(Math.max(1,dp(c,1)),softAccentBorder());
        return bg;
    }
    static android.graphics.drawable.Drawable buttonBackground(Context c,boolean primary){
        GradientDrawable shape=rounded(c,primary?primaryFill():SURFACE_MUTED,BUTTON);
        if(!primary)shape.setStroke(Math.max(1,dp(c,1)),CARD_BORDER);
        return new RippleDrawable(ColorStateList.valueOf(
            primary||darkMode?Color.argb(46,255,255,255):Color.argb(24,28,25,23)),
            shape,null);
    }
    static ColorStateList buttonText(boolean primary){
        return new ColorStateList(
            new int[][]{new int[]{-android.R.attr.state_enabled},new int[]{}},
            new int[]{primary?(onAccent()&0x00ffffff)|0x82000000:TERTIARY,primary?onAccent():INK});
    }
    public static Button button(Context c,String label,boolean primary){
        Button button=new Button(c);
        button.setText(label);
        button.setAllCaps(false);
        button.setTextSize(14.5f);
        button.setTextColor(buttonText(primary));
        button.setTypeface(font(c,true));
        button.setGravity(Gravity.CENTER);
        button.setMinHeight(dp(c,46));
        button.setMinimumHeight(dp(c,46));
        button.setMinWidth(0);
        button.setMinimumWidth(0);
        button.setPadding(dp(c,18),0,dp(c,18),0);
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
        float radius=filled?BUTTON:PILL;
        GradientDrawable mask=rounded(context,Color.WHITE,radius);
        GradientDrawable bg=null;
        if(filled){
            bg=rounded(context,SURFACE_MUTED,radius);
            bg.setStroke(Math.max(1,dp(context,1)),CARD_BORDER);
        }
        action.setBackground(new RippleDrawable(
            ColorStateList.valueOf(darkMode?0x2effffff:0x1a1c1917),bg,mask));
    }
    static View screenHeader(Activity activity,String title){
        return screenHeader(activity,title,null,null);
    }
    static View screenHeader(Activity activity,String title,View trailing){
        return screenHeader(activity,title,trailing,null);
    }
    static FrameLayout transparentHeader(Activity activity,String title,View trailing,Runnable backAction){
        FrameLayout header=new FrameLayout(activity);
        header.setPadding(dp(activity,8),dp(activity,4),dp(activity,8),dp(activity,4));
        TextView heading=label(activity,title,17,INK,true);
        heading.setGravity(Gravity.CENTER);
        heading.setSingleLine(true);
        heading.setEllipsize(TextUtils.TruncateAt.END);
        FrameLayout.LayoutParams centered=new FrameLayout.LayoutParams(-2,dp(activity,48),Gravity.CENTER);
        centered.leftMargin=dp(activity,56);
        centered.rightMargin=dp(activity,56);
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
    static View screenHeader(Activity activity,String title,View trailing,Runnable backAction){
        FrameLayout header=transparentHeader(activity,title,trailing,backAction);
        header.setBackgroundColor(CANVAS);
        LinearLayout wrapper=new LinearLayout(activity);
        wrapper.setOrientation(LinearLayout.VERTICAL);
        wrapper.addView(header,new LinearLayout.LayoutParams(-1,-2));
        View divider=new View(activity);
        divider.setBackgroundColor(SEPARATOR);
        wrapper.addView(divider,new LinearLayout.LayoutParams(-1,Math.max(1,dp(activity,1))));
        return wrapper;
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
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(context,3),dp(context,3),dp(context,3),dp(context,3));
        GradientDrawable bg=rounded(context,CONTROL,BUTTON);
        bg.setStroke(Math.max(1,dp(context,1)),CARD_BORDER);
        bar.setBackground(bg);
    }
    static Button segment(LinearLayout bar,String title,boolean selected){
        Context context=bar.getContext();
        Button choice=button(context,title,false);
        choice.setSingleLine(true);
        choice.setEllipsize(TextUtils.TruncateAt.END);
        choice.setTextSize(12.5f);
        choice.setSelected(selected);
        choice.setGravity(Gravity.CENTER);
        choice.setMinWidth(0);
        choice.setMinimumWidth(0);
        choice.setMinHeight(dp(context,38));
        choice.setMinimumHeight(dp(context,38));
        choice.setPadding(dp(context,4),0,dp(context,4),0);
        choice.setTextColor(selected?Color.WHITE:SECONDARY);
        choice.setTypeface(font(context,selected));
        GradientDrawable shape=rounded(context,primaryFill(),11);
        choice.setBackground(new RippleDrawable(ColorStateList.valueOf(
            darkMode?0x2effffff:0x1a1c1917),selected?shape:null,rounded(context,Color.WHITE,11)));
        bar.addView(choice,new LinearLayout.LayoutParams(0,dp(context,38),1));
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
            new int[]{primaryFill(),SWITCH_OFF_TRACK});
    }
}

