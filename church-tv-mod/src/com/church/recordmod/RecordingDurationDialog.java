package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.text.InputType;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

final class RecordingDurationDialog {
    interface Selection { void set(int minutes); }

    static void show(Activity activity,String title,int current,long startsAt,Selection selection){
        boolean manual=startsAt==0;
        EditText field=new EditText(activity);
        field.setSingleLine(true);
        field.setInputType(InputType.TYPE_CLASS_NUMBER);
        field.setHint("예: 75");
        field.setContentDescription("시간 입력 (분)");
        if(current>0)field.setText(String.valueOf(current));
        field.setSelectAllOnFocus(true);
        LinearLayout inset=new LinearLayout(activity);
        inset.setOrientation(LinearLayout.VERTICAL);
        int gap=AppleStyle.dp(activity,24);
        inset.setPadding(gap,0,gap,0);
        inset.addView(field,new LinearLayout.LayoutParams(-1,-2));
        if(!manual){
            TextView end=AppleStyle.label(activity,"",13,AppleStyle.SECONDARY,false);
            Runnable updateEnd=()->{
                try{
                    int minutes=Integer.parseInt(field.getText().toString());
                    if(minutes<1){end.setText("");return;}
                    java.text.DateFormat format=new java.text.SimpleDateFormat("M월 d일 HH:mm",java.util.Locale.KOREA);
                    end.setText("예정 종료 "+format.format(new java.util.Date(startsAt+minutes*60000L)));
                }catch(NumberFormatException e){end.setText("");}
            };
            field.addTextChangedListener(new android.text.TextWatcher(){
                @Override public void beforeTextChanged(CharSequence s,int start,int count,int after){}
                @Override public void onTextChanged(CharSequence s,int start,int before,int count){updateEnd.run();}
                @Override public void afterTextChanged(android.text.Editable s){}
            });
            inset.addView(end);
            updateEnd.run();
            LinearLayout presets=new LinearLayout(activity);
            int[] minutes={30,60,120};
            for(int value:minutes){
                Button choice=AppleStyle.button(activity,AppSettings.widgetDurationLabel(value),false);
                choice.setOnClickListener(v->field.setText(String.valueOf(value)));
                LinearLayout.LayoutParams size=new LinearLayout.LayoutParams(0,-2,1);
                size.setMargins(0,gap/3,gap/4,0);
                presets.addView(choice,size);
            }
            inset.addView(presets,new LinearLayout.LayoutParams(-1,-2));
        }
        String hint=manual?"다음 녹음부터 이 시간이 지나면 저장해요. 원하는 분 수를 입력해 주세요.":
            "자동으로 저장할 시간을 분 단위로 입력해 주세요.";
        AlertDialog.Builder builder=new AlertDialog.Builder(activity).setTitle(title)
            .setMessage(hint)
            .setView(inset).setNegativeButton("취소",null).setPositiveButton("적용",null);
        if(manual)builder.setNeutralButton("직접 중지",(d,w)->selection.set(0));
        AlertDialog dialog=builder.show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            try{
                int minutes=Integer.parseInt(field.getText().toString().trim());
                if(minutes<1)throw new NumberFormatException();
                selection.set(minutes);
                dialog.dismiss();
            }catch(NumberFormatException e){field.setError("1 이상의 분 수를 입력해 주세요.");}
        });
    }

    static Button audioSetting(Activity activity){
        Button button=AppleStyle.button(activity,"",false);
        updateAudioSetting(button);
        button.setOnClickListener(v->show(activity,"바로 녹음 길이",AppSettings.audioDuration(activity),0,minutes->{
            AppSettings.saveAudioDuration(activity,minutes);
            updateAudioSetting(button);
        }));
        return button;
    }
    /** Player bar "길이": one length for video and audio (audio_duration_minutes). */
    static Button lengthButton(Activity activity){
        Button button=AppleStyle.button(activity,"길이",false);
        updateLengthButton(button);
        button.setOnClickListener(v->show(activity,"녹화·녹음 길이",AppSettings.audioDuration(activity),0,minutes->{
            AppSettings.saveAudioDuration(activity,minutes);
            updateLengthButton(button);
        }));
        return button;
    }
    static void updateLengthButton(Button button){
        int minutes=AppSettings.audioDuration(button.getContext());
        button.setText("길이");
        button.setContentDescription("녹화·녹음 길이 · "+(minutes==0?"직접 중지":AppSettings.widgetDurationLabel(minutes)));
    }
    static void updateAudioSetting(Button button){
        int minutes=AppSettings.audioDuration(button.getContext());
        button.setText("녹음 길이 · "+(minutes==0?"직접 중지":AppSettings.widgetDurationLabel(minutes)));
    }
}
