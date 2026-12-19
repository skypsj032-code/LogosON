package com.church.recordmod;
import java.util.Arrays;
public final class HomeTransferTest {
    static int count;
    static void check(String input,String... expected) {
        if(!HomeTransfer.cards(input).equals(Arrays.asList(expected))) throw new AssertionError(input);
        count++;
    }
    public static void main(String[] args) {
        check("");
        check("UNKNOWN");
        check("BULLETIN,WORSHIP","guide");
        check("NEWS,WEDDING,BIRTH,CONDOLENCE,BUSINESS,OTHER","news");
        check("VIDEOS,NEWSPAPER,LIVE","feed","newspaper","live");
        check(" NEWS ,NEWS,UNKNOWN,LIVE,VIDEOS","news","live","feed");
        check("LIVE,BULLETIN,NEWS,NEWSPAPER,WORSHIP,CONDOLENCE,WEDDING,BIRTH,VIDEOS",
              "live","guide","news","newspaper","feed");
        System.out.println(count+" home transfer checks passed");
    }
}
