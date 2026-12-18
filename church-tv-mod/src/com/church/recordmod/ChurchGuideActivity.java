package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class ChurchGuideActivity extends Activity {
    static final String EXTRA_SCREEN = "church_guide_screen";
    static final String BULLETINS = "bulletins";
    static final String WORSHIP = "worship";
    static final String NEWS = "news";
    static final String NEWSPAPER = "newspaper";
    private static final String ARTICLE_ID = "article_id";
    private static final String ARTICLE_TITLE = "article_title";
    private static final String ARTICLE_DATE = "article_date";
    private static final String ARTICLE_URL = "article_url";
    private static final int NEWS_PER_PAGE = 10;
    private static final String NEWS_BODY_OPTION = "news_inline_body";
    private static final String BULLETIN_SIZE = "bulletin_reader_size";
    private static final String BULLETIN_LINES = "bulletin_reader_lines";
    private static final String BULLETIN_MARGIN = "bulletin_reader_margin";
    private static final int[] READER_SIZES = {14, 16, 18, 20, 22, 24, 26, 28};
    private static final int[] READER_LINES = {100, 115, 130, 145, 160, 180};
    private static final int[] READER_MARGINS = {8, 16, 24};
    private static final int READER_DEFAULT = 1;

    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    // Article text and photos must not queue behind list reads or each other.
    private final ExecutorService articles = Executors.newFixedThreadPool(3);
    private final List<TextView> newsBodies = new ArrayList<>();
    private LinearLayout content;
    private LinearLayout newsModeBar, newsList;
    private TextView newsStatus;
    private Button newsRetry;
    private LinearLayout newspaperBar, newspaperList;
    private TextView newspaperStatus;
    private Button newspaperMore;
    private ChurchGuideData.NewspaperSection newspaperSection;
    private LinearLayout readingPanel;
    private ScrollView scroll, articleScroll;
    private LinearLayout articlePage;
    private boolean articleOpen;
    private int articleRequest;
    private ChurchGuideData.Archive archive;
    private Button previousPage, nextPage;
    private TextView pageNumber;
    private TextView bulletinText;
    private View readingSettings;
    private boolean news, showNewsBody;
    private boolean newsLoading, newsHasMore = true;
    private int newsPageIndex, nextNewsBody;
    private int pageRequest;
    private int worshipIndex, pageIndex;
    private boolean renderedDark;
    private final MiniPlaybackShell miniPlayback = new MiniPlaybackShell(this);

    @Override public void onCreate(Bundle saved) {
        renderedDark = AppleStyle.prepare(this);
        super.onCreate(saved);
        AppleStyle.window(this);
        String screen = getIntent().getStringExtra(EXTRA_SCREEN);
        boolean worship = WORSHIP.equals(screen);
        news = NEWS.equals(screen);
        boolean newspaper = NEWSPAPER.equals(screen);
        boolean bulletin = !worship && !news && !newspaper;
        if (saved != null) {
            worshipIndex = saved.getInt("worship_index");
            pageIndex = saved.getInt("page_index");
        }
        LinearLayout root = column();
        root.setBackgroundColor(AppleStyle.CANVAS);
        if (bulletin) {
            readingSettings = LogosIcons.button(this, LogosIcons.Icon.SETTINGS, "주보 읽기 설정");
            readingSettings.setOnClickListener(v -> showReadingPanel(readingPanel.getVisibility() != View.VISIBLE));
        }
        root.addView(AppleStyle.screenHeader(this,
            newspaper ? "연세뉴스" : worship ? "예배안내" : news ? "교우소식" : "교회주보",
            readingSettings, this::leaveScreen), full());
        if (readingSettings != null) {
            readingPanel = readingControls();
            LinearLayout.LayoutParams rp = full();
            rp.setMargins(dp(16), dp(10), dp(16), dp(4));
            root.addView(readingPanel, rp);
            showReadingPanel(saved != null && saved.getBoolean("reader_open"));
        }
        if (news) {
            showNewsBody = AppSettings.prefs(this).getBoolean(NEWS_BODY_OPTION, true);
            newsModeBar = new LinearLayout(this);
            AppleStyle.segmentBar(newsModeBar);
            updateNewsMode();
            LinearLayout.LayoutParams np = full();
            np.setMargins(dp(16), dp(10), dp(16), dp(4));
            root.addView(newsModeBar, np);
        }
        if (newspaper) {
            newspaperBar = new LinearLayout(this);
            AppleStyle.segmentBar(newspaperBar);
            LinearLayout.LayoutParams np = full();
            np.setMargins(dp(16), dp(10), dp(16), dp(4));
            root.addView(newspaperBar, np);
        }
        scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        content = column();
        content.setPadding(dp(16), dp(12), dp(16), dp(22));
        scroll.addView(content, new ScrollView.LayoutParams(-1, -2));
        root.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        articleScroll = new ScrollView(this);
        articleScroll.setFillViewport(true);
        articleScroll.setVisibility(View.GONE);
        articlePage = column();
        articlePage.setPadding(dp(16), dp(14), dp(16), dp(28));
        articleScroll.addView(articlePage, new ScrollView.LayoutParams(-1, -2));
        root.addView(articleScroll, new LinearLayout.LayoutParams(-1, 0, 1));
        if (bulletin) {
            LinearLayout.LayoutParams pp = full();
            pp.leftMargin = dp(16);
            pp.rightMargin = dp(16);
            root.addView(pageControls(), pp);
        }
        miniPlayback.dock(root);
        setContentView(root);

        if (worship) showWorship();
        else if (newspaper) {
            ChurchGuideData.NewspaperSection[] sections = ChurchGuideData.NewspaperSection.values();
            int selected = saved == null ? 0 : saved.getInt("newspaper_section", 0);
            showNewspaper(sections[Math.max(0, Math.min(selected, sections.length - 1))]);
        }
        else {
            archive = new ChurchGuideData.Archive(news ? ChurchGuideData::news : ChurchGuideData::bulletins);
            if (news) showNews();
            else showPage(pageIndex);
        }
        openRequestedArticle();
    }

    static void openNews(Activity activity, ChurchGuideData.Entry entry) {
        LogosMotion.start(activity, articleIntent(activity, NEWS, entry));
    }

    static void openNewspaper(Activity activity, ChurchGuideData.Entry entry) {
        LogosMotion.start(activity, articleIntent(activity, NEWSPAPER, entry));
    }

    private static Intent articleIntent(Activity activity, String screen, ChurchGuideData.Entry entry) {
        return new Intent(activity, ChurchGuideActivity.class)
            .putExtra(EXTRA_SCREEN, screen)
            .putExtra(ARTICLE_ID, entry.id)
            .putExtra(ARTICLE_TITLE, entry.title)
            .putExtra(ARTICLE_DATE, entry.date == null ? "" : entry.date)
            .putExtra(ARTICLE_URL, entry.url == null ? "" : entry.url);
    }

    private void openRequestedArticle() {
        String id = getIntent().getStringExtra(ARTICLE_ID);
        if (id == null || (!news && newspaperSection == null)) return;
        String title = getIntent().getStringExtra(ARTICLE_TITLE);
        String date = getIntent().getStringExtra(ARTICLE_DATE);
        String url = getIntent().getStringExtra(ARTICLE_URL);
        openEntry(new ChurchGuideData.Entry(id, title == null ? "" : title,
            date == null ? "" : date, url == null ? "" : url), news);
    }

    private void leaveScreen() { onBackPressed(); }

    @Override protected void onSaveInstanceState(Bundle state) {
        state.putInt("worship_index", worshipIndex);
        state.putInt("page_index", pageIndex);
        if (newspaperSection != null) state.putInt("newspaper_section", newspaperSection.ordinal());
        state.putBoolean("reader_open", readingPanel != null && readingPanel.getVisibility() == View.VISIBLE);
        super.onSaveInstanceState(state);
    }

    @Override public void onBackPressed() {
        if (articleOpen) closeArticle();
        else if (readingPanel != null && readingPanel.getVisibility() == View.VISIBLE) showReadingPanel(false);
        else LogosNavigation.backOrHome(this);
    }

    @Override protected void onResume() {
        super.onResume();
        if (AppleStyle.refreshIfChanged(this, renderedDark)) return;
        miniPlayback.onResume();
    }

    @Override protected void onPause() {
        miniPlayback.onPause();
        super.onPause();
    }

    @Override protected void onStop() {
        miniPlayback.onStop();
        super.onStop();
    }

    @Override protected void onDestroy() {
        pageRequest++;
        worker.shutdown();
        articles.shutdown();
        super.onDestroy();
    }

    private View pageControls() {
        LinearLayout bar = new LinearLayout(this);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(0, dp(6), 0, dp(8));
        previousPage = readerButton("이전 주보");
        nextPage = readerButton("다음 주보");
        previousPage.setOnClickListener(v -> showPage(pageIndex + 1));
        nextPage.setOnClickListener(v -> showPage(pageIndex - 1));
        bar.addView(previousPage, new LinearLayout.LayoutParams(0, -2, 1));
        pageNumber = AppleStyle.label(this, "", 13, AppleStyle.SECONDARY, true);
        pageNumber.setGravity(Gravity.CENTER);
        pageNumber.setPadding(dp(12), 0, dp(12), 0);
        bar.addView(pageNumber, new LinearLayout.LayoutParams(-2, -2));
        bar.addView(nextPage, new LinearLayout.LayoutParams(0, -2, 1));
        return bar;
    }

    private void showPage(int index) {
        final int request = ++pageRequest;
        pageIndex = index;
        previousPage.setEnabled(false);
        nextPage.setEnabled(false);
        scroll.scrollTo(0, 0);
        loading("주보를 불러오는 중…");
        read(() -> archive.read(index, 1), page -> {
            if (request != pageRequest) return;
            if (page.entries.isEmpty() && index > 0) {
                showPage(index - 1);
            } else if (page.entries.isEmpty()) {
                pageError(index);
            } else {
                ChurchGuideData.Entry entry = page.entries.get(0);
                read(() -> ChurchGuideData.issue(entry.id), body -> {
                    renderBulletin(entry, body);
                    enablePageControls(page.hasMore);
                }, () -> pageError(index));
            }
        }, () -> { if (request == pageRequest) pageError(index); });
    }

    private void enablePageControls(boolean hasOlder) {
        previousPage.setEnabled(hasOlder);
        nextPage.setEnabled(pageIndex > 0);
    }

    private void pageError(int index) {
        showError("주보를 불러오지 못했어요.", () -> showPage(index));
        enablePageControls(false);
    }

    private void updateNewsMode() {
        newsModeBar.removeAllViews();
        AppleStyle.segment(newsModeBar, "제목만", !showNewsBody).setOnClickListener(v -> setNewsMode(false));
        AppleStyle.segment(newsModeBar, "본문 함께", showNewsBody).setOnClickListener(v -> setNewsMode(true));
    }

    private void setNewsMode(boolean includeBody) {
        if (showNewsBody == includeBody) return;
        showNewsBody = includeBody;
        AppSettings.prefs(this).edit().putBoolean(NEWS_BODY_OPTION, includeBody).apply();
        updateNewsMode();
        for (TextView body : newsBodies) body.setVisibility(showNewsBody ? View.VISIBLE : View.GONE);
        loadNewsBodies();
    }

    private void showNews() {
        newsList = surface();
        content.addView(newsList, full());
        newsStatus = AppleStyle.label(this, "", 14, AppleStyle.SECONDARY, false);
        newsStatus.setGravity(Gravity.CENTER);
        newsStatus.setPadding(0, dp(24), 0, dp(16));
        newsStatus.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        content.addView(newsStatus, full());
        newsRetry = readerButton("다시 시도");
        newsRetry.setOnClickListener(v -> loadNextNews());
        content.addView(newsRetry, full());
        scroll.getViewTreeObserver().addOnScrollChangedListener(this::maybeLoadNews);
        content.addOnLayoutChangeListener((view, l, t, r, b, oldL, oldT, oldR, oldB) -> content.post(this::maybeLoadNews));
        loadNextNews();
    }

    private void maybeLoadNews() {
        if (newsRetry.getVisibility() != View.VISIBLE && scroll.getHeight() > 0
            && scroll.getScrollY() + scroll.getHeight() >= content.getBottom() - dp(160)) loadNextNews();
    }

    private void loadNextNews() {
        if (newsLoading || !newsHasMore || isFinishing() || isDestroyed()) return;
        newsLoading = true;
        newsRetry.setVisibility(View.GONE);
        setNewsStatus(""); newsList.setContentDescription("교우소식을 불러오는 중");
        int index = newsPageIndex;
        read(() -> archive.read(index, NEWS_PER_PAGE), batch -> {
            appendNews(batch.entries);
            newsPageIndex++;
            newsHasMore = batch.hasMore;
            newsLoading = false;
            setNewsStatus(newsHasMore ? "" : newsBodies.isEmpty()
                ? "아직 올라온 교우소식이 없어요." : "마지막 교우소식까지 불러왔어요.");
        }, () -> {
            newsLoading = false;
            newsRetry.setVisibility(View.VISIBLE);
            setNewsStatus(newsBodies.isEmpty() ? "교우소식을 불러오지 못했어요." : "지난 교우소식을 불러오지 못했어요.");
        });
    }

    private void setNewsStatus(String message) {
        newsStatus.setText(message);
        newsStatus.setVisibility(message.isEmpty() ? View.GONE : View.VISIBLE);
    }

    private void appendNews(List<ChurchGuideData.Entry> entries) {
        // ponytail: Keep appended rows mounted for this visit so the mode switch never resets the list.
        for (ChurchGuideData.Entry entry : entries) {
            LinearLayout item = addNewsRow(this, newsList, entry, () -> openEntry(entry, true));
            TextView body = AppleStyle.label(this, "", 14, AppleStyle.SECONDARY, false); body.setMinHeight(dp(42)); body.setContentDescription("본문을 불러오는 중");
            body.setTag(entry.id);
            body.setVisibility(showNewsBody ? View.VISIBLE : View.GONE);
            body.setLineSpacing(dp(3), 1.04f);
            LinearLayout.LayoutParams spacing = full();
            spacing.topMargin = dp(7);
            insertBeforeDate(item, body, spacing);
            newsBodies.add(body);
        }
        loadNewsBodies();
    }

    private void loadNewsBodies() {
        if (!showNewsBody) return;
        while (nextNewsBody < newsBodies.size()) {
            TextView view = newsBodies.get(nextNewsBody++);
            AppleStyle.pulse(view);
            String id = (String) view.getTag();
            ChurchGuideData.fetches().execute(() -> {
                String body;
                try {
                    body = ChurchGuideData.newsBody(id);
                } catch (IOException unavailable) {
                    body = "";
                }
                String text = body;
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    AppleStyle.stopPulse(view);
                    view.setText(text.isEmpty() ? "제목을 눌러 원문을 확인해 주세요." : text);
                    view.setContentDescription(null);
                    if (!text.isEmpty()) view.setTextColor(AppleStyle.INK);
                });
            });
        }
    }

    private void showNewspaper(ChurchGuideData.NewspaperSection section) {
        if (section == newspaperSection) return;
        newspaperSection = section;
        archive = new ChurchGuideData.Archive(page -> ChurchGuideData.newspaper(section, page));
        pageIndex = 0;
        newspaperBar.removeAllViews();
        for (ChurchGuideData.NewspaperSection option : ChurchGuideData.NewspaperSection.values())
            AppleStyle.segment(newspaperBar, option.label, option == section)
                .setOnClickListener(v -> showNewspaper(option));
        content.removeAllViews();
        scroll.scrollTo(0, 0);
        newspaperList = surface();
        content.addView(newspaperList, full());
        newspaperStatus = AppleStyle.label(this, "", 14, AppleStyle.SECONDARY, false);
        newspaperStatus.setGravity(Gravity.CENTER);
        newspaperStatus.setPadding(0, dp(15), 0, dp(10));
        newspaperStatus.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        content.addView(newspaperStatus, full());
        newspaperMore = readerButton("지난 기사 더 보기");
        newspaperMore.setOnClickListener(v -> loadNewspaperPage());
        content.addView(newspaperMore, full());
        loadNewspaperPage();
    }

    private void loadNewspaperPage() {
        int request = ++pageRequest;
        int index = pageIndex;
        ChurchGuideData.Archive selected = archive;
        newspaperMore.setVisibility(View.GONE);
        newspaperStatus.setVisibility(View.VISIBLE);
        newspaperStatus.setText(""); newspaperStatus.setContentDescription("기사를 불러오는 중");
        read(() -> selected.read(index, NEWS_PER_PAGE), batch -> {
            if (request != pageRequest) return;
            for (ChurchGuideData.Entry entry : batch.entries)
                addArticleRow(this, newspaperList, entry, () -> openEntry(entry, false));
            pageIndex++;
            newspaperStatus.setText("아직 올라온 기사가 없어요.");
            newspaperStatus.setVisibility(newspaperList.getChildCount() == 0 ? View.VISIBLE : View.GONE);
            newspaperMore.setText("지난 기사 더 보기");
            newspaperMore.setVisibility(batch.hasMore ? View.VISIBLE : View.GONE);
        }, () -> {
            if (request != pageRequest) return;
            newspaperStatus.setText("기사를 불러오지 못했어요.");
            newspaperMore.setText("다시 시도");
            newspaperMore.setVisibility(View.VISIBLE);
        });
    }

    static LinearLayout addNewsRow(Activity activity, LinearLayout list, ChurchGuideData.Entry entry, Runnable open) {
        String name = ChurchGuideData.newsDisplayTitle(entry.title).replaceFirst("^\\d+\\.\\s+(?=\\S)", "");
        String topic = "";
        switch (ChurchGuideData.newsTopic(name, "")) {
            case CONDOLENCE: topic = "조의"; break;
            case WEDDING: topic = "결혼"; break;
            case BIRTH: topic = "출산"; break;
            case BUSINESS: topic = "개업"; break;
            default: break;
        }
        return addGuideRow(activity, list, name, topic, entry.date, open);
    }

    static LinearLayout addArticleRow(Activity activity, LinearLayout list, ChurchGuideData.Entry entry, Runnable open) {
        String name = ChurchGuideData.newsDisplayTitle(entry.title);
        int end = name.startsWith("[") ? name.indexOf(']') : -1;
        if (end > 1 && end < name.length() - 1)
            return addGuideRow(activity, list, name.substring(end + 1).trim(), name.substring(1, end).trim(), entry.date, open);
        return addGuideRow(activity, list, name, "", entry.date, open);
    }

    private static LinearLayout addGuideRow(Activity activity, LinearLayout list, String name, String topic, String date, Runnable open) {
        LinearLayout item = new LinearLayout(activity);
        item.setOrientation(LinearLayout.HORIZONTAL);
        item.setGravity(Gravity.CENTER_VERTICAL);
        item.setPadding(AppleStyle.dp(activity, 15), AppleStyle.dp(activity, 11),
            AppleStyle.dp(activity, 12), AppleStyle.dp(activity, 11));
        item.setMinimumHeight(AppleStyle.dp(activity, 48));
        item.setFocusable(true);
        AppleStyle.quietAction(item, false);
        LinearLayout textCol = new LinearLayout(activity);
        textCol.setOrientation(LinearLayout.VERTICAL);
        if (!topic.isEmpty()) {
            TextView caption = AppleStyle.label(activity, topic, 12, AppleStyle.ACCENT, true);
            caption.setPadding(0, 0, 0, AppleStyle.dp(activity, 3));
            textCol.addView(caption, full());
        }
        TextView title = AppleStyle.label(activity, name, 14, AppleStyle.INK, true);
        textCol.addView(title, full());
        TextView dateLabel = AppleStyle.label(activity, date, 12, AppleStyle.TERTIARY, false);
        dateLabel.setPadding(0, AppleStyle.dp(activity, 4), 0, 0);
        dateLabel.setVisibility(date.isEmpty() ? View.GONE : View.VISIBLE);
        textCol.addView(dateLabel, full());
        item.addView(textCol, new LinearLayout.LayoutParams(0, -2, 1));
        ImageView chevron = LogosIcons.image(activity, LogosIcons.Icon.CHEVRON, AppleStyle.TERTIARY);
        LinearLayout.LayoutParams cp = new LinearLayout.LayoutParams(
            AppleStyle.dp(activity, 20), AppleStyle.dp(activity, 20));
        cp.leftMargin = AppleStyle.dp(activity, 8);
        item.addView(chevron, cp);
        item.setOnClickListener(v -> open.run());
        addRow(list, item);
        return item;
    }

    static void insertBeforeDate(LinearLayout item, TextView text, LinearLayout.LayoutParams spacing) {
        LinearLayout target = (item.getOrientation() == LinearLayout.HORIZONTAL
            && item.getChildCount() > 0 && item.getChildAt(0) instanceof LinearLayout)
            ? (LinearLayout) item.getChildAt(0) : item;
        target.addView(text, Math.max(0, target.getChildCount() - 1), spacing);
    }

    private void openEntry(ChurchGuideData.Entry entry, boolean community) {
        articleOpen = true;
        scroll.setVisibility(View.GONE);
        if (newsModeBar != null) newsModeBar.setVisibility(View.GONE);
        if (newspaperBar != null) newspaperBar.setVisibility(View.GONE);
        articleScroll.setVisibility(View.VISIBLE);
        articleScroll.scrollTo(0, 0);
        articlePage.removeAllViews();
        String title = ChurchGuideData.newsDisplayTitle(entry.title);
        if (community) title = title.replaceFirst("^\\d+\\.\\s+(?=\\S)", "");
        articlePage.addView(AppleStyle.label(this, title, 22, AppleStyle.INK, true), full());
        if (!entry.date.isEmpty()) {
            TextView date = AppleStyle.label(this, entry.date, 13, AppleStyle.SECONDARY, false);
            date.setPadding(0, dp(6), 0, 0);
            articlePage.addView(date, full());
        }
        TextView loading = AppleStyle.label(this, "", 16, AppleStyle.SECONDARY, false); loading.setMinHeight(dp(40)); loading.setContentDescription("본문을 불러오는 중"); AppleStyle.pulse(loading);
        loading.setPadding(0, dp(16), 0, 0);
        articlePage.addView(loading, full());
        int request = ++articleRequest;
        articles.execute(() -> {
            List<ChurchGuideData.ArticlePiece> pieces;
            try {
                pieces = community ? ChurchGuideData.newsPieces(entry.id)
                    : ChurchGuideData.newspaperPieces(entry.url);
            } catch (IOException unavailable) {
                pieces = new ArrayList<>();
            }
            List<ChurchGuideData.ArticlePiece> loaded = pieces;
            runOnUiThread(() -> showArticle(request, loaded));
        });
    }

    private void showArticle(int request, List<ChurchGuideData.ArticlePiece> pieces) {
        if (request != articleRequest || isFinishing() || isDestroyed() || articlePage.getChildCount() == 0) return;
        articlePage.removeViewAt(articlePage.getChildCount() - 1);
        if (pieces.isEmpty()) {
            TextView empty = AppleStyle.centerLabel(this, "본문을 불러오지 못했어요.", 16, AppleStyle.SECONDARY, false);
            empty.setPadding(dp(16), dp(16), dp(16), 0);
            articlePage.addView(empty, full());
            return;
        }
        for (ChurchGuideData.ArticlePiece piece : pieces) {
            if (piece.imageUrl != null) {
                ImageView photo = new ImageView(this);
                photo.setAdjustViewBounds(true);
                photo.setScaleType(ImageView.ScaleType.FIT_CENTER);
                photo.setContentDescription("소식 사진");
                LinearLayout.LayoutParams spacing = full();
                spacing.topMargin = dp(12);
                articlePage.addView(photo, spacing);
                loadArticlePhoto(photo, piece.imageUrl);
            } else {
                TextView body = AppleStyle.label(this, piece.text, 16, AppleStyle.INK, false);
                body.setTextIsSelectable(true);
                body.setLineSpacing(dp(4), 1.08f);
                LinearLayout.LayoutParams spacing = full();
                spacing.topMargin = dp(12);
                articlePage.addView(body, spacing);
            }
        }
    }

    private void loadArticlePhoto(ImageView photo, String url) {
        articles.execute(() -> {
            Bitmap bitmap = null;
            java.net.HttpURLConnection conn = null;
            try {
                conn = (java.net.HttpURLConnection) new java.net.URL(url).openConnection();
                conn.setConnectTimeout(7000);
                conn.setReadTimeout(7000);
                conn.setInstanceFollowRedirects(true);
                conn.setRequestProperty("User-Agent", "YonseiChurchMobile/1.0 Android");
                if (conn.getResponseCode() != 200) return;
                java.io.InputStream in = conn.getInputStream();
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                byte[] buffer = new byte[8192];
                int n;
                while ((n = in.read(buffer)) != -1) {
                    if (out.size() + n > 4 * 1024 * 1024) break;
                    out.write(buffer, 0, n);
                }
                in.close();
                byte[] bytes = out.toByteArray();
                BitmapFactory.Options options = new BitmapFactory.Options();
                options.inJustDecodeBounds = true;
                BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
                int target = Math.max(photo.getWidth(), getResources().getDisplayMetrics().widthPixels);
                options.inSampleSize = 1;
                int edge = Math.max(options.outWidth, options.outHeight);
                while (options.inSampleSize < 32 && edge / options.inSampleSize / 2 >= target)
                    options.inSampleSize *= 2;
                options.inJustDecodeBounds = false;
                bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
            } catch (Exception ignored) {
            } finally {
                if (conn != null) conn.disconnect();
            }
            Bitmap ready = bitmap;
            if (ready == null) return;
            runOnUiThread(() -> {
                if (!isFinishing() && !isDestroyed() && photo.getParent() != null) photo.setImageBitmap(ready);
            });
        });
    }

    private void closeArticle() {
        articleOpen = false;
        articleRequest++;
        articleScroll.setVisibility(View.GONE);
        articlePage.removeAllViews();
        scroll.setVisibility(View.VISIBLE);
        if (newsModeBar != null) newsModeBar.setVisibility(View.VISIBLE);
        if (newspaperBar != null) newspaperBar.setVisibility(View.VISIBLE);
    }

    private void officialLink(String label, String url) {
        Button open = readerButton(label);
        open.setOnClickListener(v -> openOfficial(this, url));
        LinearLayout.LayoutParams spacing = full();
        spacing.topMargin = dp(8);
        content.addView(open, spacing);
    }

    static void openOfficial(Activity activity, String url) {
        Bundle tab = new Bundle();
        tab.putBinder("android.support.customtabs.extra.SESSION", null);
        Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url)).putExtras(tab);
        try {
            activity.startActivity(intent);
        } catch (ActivityNotFoundException unavailable) {
            Toast.makeText(activity, "링크를 열 수 있는 브라우저가 없어요.", Toast.LENGTH_SHORT).show();
        }
    }

    private void showWorship() {
        loading("예배 시간을 불러오는 중…");
        read(ChurchGuideData::worship, this::renderWorship,
            () -> showError("예배안내를 불러오지 못했어요.", this::showWorship));
    }

    private void renderWorship(List<ChurchGuideData.Group> groups) {
        worshipIndex = Math.min(worshipIndex, groups.size() - 1);
        ChurchGuideData.Group group = groups.get(worshipIndex);
        content.removeAllViews();
        Button select = AppleStyle.button(this, group.title, false);
        select.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
        select.setPadding(dp(14), dp(8), dp(14), dp(8));
        select.setBackground(AppleStyle.pressable(this, AppleStyle.rounded(this, AppleStyle.SURFACE, AppleStyle.INPUT)));
        LogosIcons.end(select, LogosIcons.Icon.DOWN);
        content.addView(select, full());
        select.setOnClickListener(v -> {
            String[] labels = new String[groups.size()];
            for (int index = 0; index < labels.length; index++) labels[index] = groups.get(index).title;
            AppleStyle.dialogBuilder(this,"예배 분류")
                .setSingleChoiceItems(labels, worshipIndex, (dialog, index) -> {
                    worshipIndex = index;
                    dialog.dismiss();
                    renderWorship(groups);
                }).setNegativeButton("닫기", null).show();
        });
        LinearLayout list = surface();
        LinearLayout.LayoutParams spacing = full();
        spacing.topMargin = dp(12);
        content.addView(list, spacing);
        for (ChurchGuideData.Event event : group.events) {
            LinearLayout item = column();
            item.setPadding(dp(15), dp(10), dp(15), dp(10));
            if (!event.name.isEmpty())
                item.addView(AppleStyle.label(this, event.name, 16, AppleStyle.INK, true), full());
            if (!event.time.isEmpty())
                item.addView(AppleStyle.label(this, event.time, 16, AppleStyle.ACCENT, true), full());
            if (!event.place.isEmpty())
                item.addView(AppleStyle.label(this, event.place, 13, AppleStyle.SECONDARY, false), full());
            addRow(list, item);
        }
        scroll.scrollTo(0, 0);
    }

    private void renderBulletin(ChurchGuideData.Entry entry, String body) {
        content.removeAllViews();
        TextView date = AppleStyle.label(this, ChurchGuideData.bulletinHeading(entry.title), 23, AppleStyle.INK, true);
        date.setPadding(dp(2), 0, dp(2), dp(10));
        if (android.os.Build.VERSION.SDK_INT >= 28) date.setAccessibilityHeading(true);
        content.addView(date, full());
        LinearLayout paper = surface();
        bulletinText = AppleStyle.label(this, "", 16, AppleStyle.INK, false);
        if (body.isEmpty()) {
            bulletinText.setText("이 호의 글 본문은 교회 사이트에서 확인해 주세요.");
        } else {
            String display = body;
            String issueDate = ChurchGuideData.bulletinIssueDate(entry.title);
            if (!issueDate.isEmpty()) {
                String firstLine = body.split("\\r?\\n", 2)[0];
                String bodyDate = ChurchGuideData.bulletinIssueDate(firstLine);
                if (issueDate.equals(bodyDate) || firstLine.trim().matches(java.util.regex.Pattern.quote(
                    issueDate.substring(issueDate.indexOf('년') + 1).trim()) + "\\s*교회\\s*주보"))
                    display = body.substring(firstLine.length()).trim();
            }
            android.text.SpannableString styled = new android.text.SpannableString(display);
            java.util.regex.Matcher heading = java.util.regex.Pattern.compile("(?m)^[ \\t]*(제목|본문)\\s*[:：][^\\r\\n]+").matcher(display);
            while (heading.find() && heading.start() < 300) {
                styled.setSpan(new android.text.style.StyleSpan(android.graphics.Typeface.BOLD),
                    heading.start(), heading.end(), android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                if ("제목".equals(heading.group(1)))
                    styled.setSpan(new android.text.style.RelativeSizeSpan(1.12f),
                        heading.start(), heading.end(), android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            }
            bulletinText.setText(styled);
        }
        bulletinText.setTextIsSelectable(!body.isEmpty());
        applyReadingSettings();
        paper.addView(bulletinText, full());
        content.addView(paper, full());
        officialLink("공식 주보 열기", entry.url);
    }

    private void showReadingPanel(boolean open) {
        readingPanel.setVisibility(open ? View.VISIBLE : View.GONE);
        readingSettings.setSelected(open);
        readingSettings.setContentDescription(open ? "주보 읽기 설정 닫기" : "주보 읽기 설정");
        AppleStyle.quietAction(readingSettings, open);
    }

    private LinearLayout readingControls() {
        LinearLayout panel = surface();
        AppleStyle.Stepper size = readingOption(panel, "글자 크기", BULLETIN_SIZE, unitLabels(READER_SIZES, ""));
        AppleStyle.Stepper lines = readingOption(panel, "줄 간격", BULLETIN_LINES, unitLabels(READER_LINES, "%"));
        AppleStyle.Stepper margin = readingOption(panel, "좌우 여백", BULLETIN_MARGIN, new String[]{"좁게", "보통", "넓게"});
        Button reset = readerButton("기본값으로");
        reset.setTextColor(AppleStyle.ACCENT);
        reset.setOnClickListener(v -> {
            AppSettings.prefs(this).edit().remove(BULLETIN_SIZE).remove(BULLETIN_LINES).remove(BULLETIN_MARGIN).apply();
            size.setStep(READER_DEFAULT);
            lines.setStep(READER_DEFAULT);
            margin.setStep(READER_DEFAULT);
            applyReadingSettings();
        });
        addRow(panel, reset);
        return panel;
    }

    private static String[] unitLabels(int[] values, String suffix) {
        String[] labels = new String[values.length];
        for (int i = 0; i < labels.length; i++) labels[i] = values[i] + suffix;
        return labels;
    }

    private AppleStyle.Stepper readingOption(LinearLayout panel, String title, String key, String[] labels) {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(15), 0, dp(8), 0);
        row.addView(AppleStyle.label(this, title, 15, AppleStyle.INK, true), new LinearLayout.LayoutParams(0, -2, 1));
        AppleStyle.Stepper control = new AppleStyle.Stepper(this, title, labels, readingStep(key, labels.length), index -> {
            AppSettings.prefs(this).edit().putInt(key, index).apply();
            applyReadingSettings();
        });
        row.addView(control, new LinearLayout.LayoutParams(-2, -2));
        addRow(panel, row);
        return control;
    }

    private int readingStep(String key, int count) {
        int index = AppSettings.prefs(this).getInt(key, READER_DEFAULT);
        return index >= 0 && index < count ? index : READER_DEFAULT;
    }

    private void applyReadingSettings() {
        if (bulletinText == null) return;
        bulletinText.setTextSize(READER_SIZES[readingStep(BULLETIN_SIZE, READER_SIZES.length)]);
        bulletinText.setLineSpacing(0, READER_LINES[readingStep(BULLETIN_LINES, READER_LINES.length)] / 100f);
        int margin = dp(READER_MARGINS[readingStep(BULLETIN_MARGIN, READER_MARGINS.length)]);
        bulletinText.setPadding(margin, dp(15), margin, dp(15));
    }

    private void loading(String message) {
        bulletinText = null;
        content.removeAllViews();
        if (message.contains("불러오는 중")) {
            content.addView(AppleStyle.spinner(this, message), full());
            return;
        }
        TextView status = AppleStyle.label(this, message, 14, AppleStyle.SECONDARY, false);
        status.setGravity(Gravity.CENTER);
        status.setPadding(0, dp(24), 0, dp(16));
        content.addView(status, full());
    }

    private void showError(String message, Runnable retry) {
        loading(message);
        Button button = AppleStyle.button(this, "다시 시도", false);
        button.setOnClickListener(v -> retry.run());
        content.addView(button, full());
    }

    private interface Read<T> { T run() throws Exception; }
    private interface Loaded<T> { void show(T value); }

    private <T> void read(Read<T> task, Loaded<T> loaded, Runnable failed) {
        worker.execute(() -> {
            try {
                T value = task.run();
                runOnUiThread(() -> { if (!isFinishing() && !isDestroyed()) loaded.show(value); });
            } catch (Exception error) {
                AppLog.w("LogosboxChurch", "Could not read church guide", error);
                runOnUiThread(() -> { if (!isFinishing() && !isDestroyed()) failed.run(); });
            }
        });
    }

    private Button readerButton(String label) {
        Button button = AppleStyle.button(this, label, false);
        AppleStyle.quietAction(button, false);
        button.setMinimumHeight(dp(40));
        return button;
    }

    private LinearLayout surface() {
        LinearLayout card = column();
        card.setBackground(AppleStyle.cardBackground(this));
        card.setClipToOutline(true);
        AppleStyle.styleCardElevation(card);
        return card;
    }

    private static void addRow(LinearLayout list, View row) {
        if (list.getChildCount() > 0) {
            AppleStyle.addDivider(list, 16);
        }
        list.addView(row, full());
    }

    private LinearLayout column() {
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        return column;
    }
    private static LinearLayout.LayoutParams full() { return new LinearLayout.LayoutParams(-1, -2); }
    private int dp(int value) { return AppleStyle.dp(this, value); }
}
