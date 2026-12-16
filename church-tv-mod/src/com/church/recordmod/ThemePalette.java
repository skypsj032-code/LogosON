package com.church.recordmod;

/** Accessible surfaces and text colors shared by the native app screens. */
final class ThemePalette {
    static final int BRAND=0xffb51e3b;
    static final int LIGHT_INK=0xff2d2438;
    static final int LIGHT_ACCENT=0xff4a5bc4;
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
            new ThemePalette(0xff1c1322,0xff2c2430,0xfff5f1f6,0xffc4bac8,
                0xffb3a8b8,0xff3a3040,0xffffbac4,0xff3a2430,0xff8bddaf,0xffd8d0dc,
                0xff3d3343,0xff7a6e80):
            new ThemePalette(0xfffcf6f2,0xffffffff,LIGHT_INK,0xff6b5f70,
                0xff736779,0xfff0e6e3,LIGHT_ACCENT,0xfffdebf0,0xff146449,0xff554a5c,
                0xffede2e1,0xff8e8290);
    }
}
