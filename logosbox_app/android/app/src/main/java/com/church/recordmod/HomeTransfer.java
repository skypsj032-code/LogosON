package com.church.recordmod;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;

public final class HomeTransfer {
    private HomeTransfer() {}
    public static List<String> cards(String old) {
        LinkedHashSet<String> out = new LinkedHashSet<>();
        for (String id : old.split(",")) {
            switch(id.trim()) {
                case "LIVE": out.add("live"); break;
                case "BULLETIN": case "WORSHIP": out.add("guide"); break;
                case "NEWS": case "CONDOLENCE": case "WEDDING": case "BIRTH":
                case "BUSINESS": case "OTHER": out.add("news"); break;
                case "NEWSPAPER": out.add("newspaper"); break;
                case "VIDEOS": out.add("feed"); break;
                default: break;
            }
        }
        return new ArrayList<>(out);
    }
}
