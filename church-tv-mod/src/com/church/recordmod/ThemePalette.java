package com.church.recordmod;

/** Accessible surfaces and text colors shared by the native app screens. */
final class ThemePalette {
    static final int BRAND=0xff0071e3;
    static final int LIGHT_INK=0xff000000;
    static final int LIGHT_ACCENT=0xff0071e3;
    final int canvas,surface,ink,secondary,tertiary,separator,accent,softRed,green;
    final int guideOnCanvas;
    final int control,controlBorder;
    private ThemePalette(int canvas,int surface,int ink,int secondary,int tertiary,
                         int separator,int accent,int softRed,int green,int guideOnCanvas,
                         int control,int controlBorder){
        this.canvas=canvas;this.surface=surface;this.ink=ink;
        this.secondary=secondary;this.tertiary=tertiary;this.separator=separator;
        this.accent=accent;this.softRed=softRed;this.green=green;this.guideOnCanvas=guideOnCanvas;
        this.control=control;this.controlBorder=controlBorder;
    }
    static ThemePalette forDark(boolean dark){
        return dark?
            new ThemePalette(0xff000000,0xff242426,0xffffffff,0xffe5e5ea,
                0xffd1d1d6,0xff48484a,0xff0a84ff,0xff3a1d22,0xff30d158,0xffd1d1d6,
                0xff3a3a3c,0xff636366):
            new ThemePalette(0xffffffff,0xffe8e8ef,LIGHT_INK,0xff111114,
                0xff242426,0xffb9b9c4,LIGHT_ACCENT,0xffffe9ec,0xff248a3d,0xff1c1c1e,
                0xffe5e5ea,0xffc7c7cc);
    }
}
