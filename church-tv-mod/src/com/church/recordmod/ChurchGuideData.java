package com.church.recordmod;

import android.text.Html;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Reads the church's public bulletins, worship schedule, and community news. */
final class ChurchGuideData {
    private static final String CHURCH = "https://app.yonsei.or.kr";
    private static final String WEBSITE = "https://www.yonsei.or.kr";
    private static final String BULLETINS = CHURCH + "/page/subp.html?cd=YN002";
    private static final String WORSHIP = CHURCH + "/worship/worship_list.html";
    static final String NEWS = WEBSITE + "/mc/page/subp.html?cd=YNO02";
    private static final String NEWSPAPER = "https://news.yonsei.or.kr/mc/page/subp.html?cd=";
    private static final int HTML_LIMIT = 1024 * 1024;
    private static final int HTML_CACHE_MAX = 60;
    private static final Map<String, String> HTML_CACHE = Collections.synchronizedMap(
        new LinkedHashMap<String, String>(32, 0.75f, true) {
            @Override protected boolean removeEldestEntry(Map.Entry<String, String> eldest) {
                return size() > HTML_CACHE_MAX;
            }
        });
    private static final ExecutorService FETCHES = Executors.newFixedThreadPool(8, runnable -> {
        Thread thread = new Thread(runnable, "ChurchHtml");
        thread.setDaemon(true);
        return thread;
    });
    private static final int HTML = Pattern.CASE_INSENSITIVE | Pattern.DOTALL;
    // ponytail: These patterns only cover the official church templates.
    private static final Pattern BULLETIN_LINK = Pattern.compile(
        "<div\\b[^>]*\\bonclick\\s*=\\s*\"location\\.href='/page/subp\\.html\\?cd=YN002(?:&amp;|&)mo=_view(?:&amp;|&)seq=([0-9]+)[^']*'[^>]*>", HTML);
    private static final Pattern YEAR = Pattern.compile("<h5\\b[^>]*>(.*?)</h5>", HTML);
    private static final Pattern BULLETIN_TITLE_DATE = Pattern.compile(
        "^(\\d{4}년\\s*\\d{1,2}월\\s*\\d{1,2}일)\\s*교회\\s*주보$");
    private static final Pattern TITLE = tagged("p", "text-overflo");
    private static final Pattern DATE = tagged("p", "list-date");
    private static final Pattern PAGE_LINK = Pattern.compile(
        "href\\s*=\\s*['\"]\\?pno=([0-9]{1,6})(?:&amp;|&)cd=YN002\\b", HTML);
    private static final Pattern NEWS_LINK = Pattern.compile(
        "href\\s*=\\s*['\"](/mc/page/subp\\.html\\?cd=YNO02(?:&amp;|&)mo=_view(?:&amp;|&)seq=([0-9]{1,12})(?:&amp;|&)pno=[0-9]{1,6})['\"][^>]*>(.*?)</a>", HTML);
    private static final Pattern NEWS_DATE = Pattern.compile("\\b[0-9]{4}-[0-9]{2}-[0-9]{2}\\b");
    private static final Pattern NEWS_PAGE_LINK = Pattern.compile(
        "href\\s*=\\s*['\"]\\?pno=([0-9]{1,6})(?:&amp;|&)cd=YNO02\\b", HTML);
    private static final Pattern ARTICLE = Pattern.compile("<article\\b[^>]*>(.*?)</article>", HTML);
    private static final Pattern ARTICLE_LINK = Pattern.compile(
        "href\\s*=\\s*['\"](?:\\.\\./page/|/mc/page/)subp\\.html\\?cd=([0-9]+r[0-9]+)(?:&amp;|&)mo=_view(?:&amp;|&)seq=([0-9]{1,12})['\"]", HTML);
    private static final Pattern ARTICLE_TITLE = tagged("h5", "news-tit");
    private static final Pattern ARTICLE_DATE = tagged("p", "date");
    private static final Pattern ARTICLE_DATE_PARTS = Pattern.compile(
        "([0-9]{4})년\\s*([0-9]{1,2})월\\s*([0-9]{1,2})일");
    private static final Pattern ARTICLE_BODY = Pattern.compile(
        "<div\\b[^>]*\\bid\\s*=\\s*['\"]news-ct['\"][^>]*>", HTML);
    private static final Pattern BODY = Pattern.compile("<div\\b[^>]*\\bid=['\"]contents-a['\"][^>]*>", HTML);
    private static final Pattern NEWS_BODY = Pattern.compile(
        "<div\\b[^>]*\\bclass\\s*=\\s*['\"][^'\"]*\\bsub-content\\b[^'\"]*['\"][^>]*>", HTML);
    private static final Pattern DIV = Pattern.compile("<(/?)div\\b[^>]*>", HTML);
    private static final Pattern WORSHIP_SELECTOR = Pattern.compile(
        "<select\\b[^>]*\\bmyListener\\s*\\([^>]*>(.*?)</select>", HTML);
    private static final Pattern OPTION = Pattern.compile(
        "<option\\b[^>]*\\bvalue\\s*=\\s*['\"]([0-9]+)['\"][^>]*>(.*?)</option>", HTML);
    private static final Pattern SECTION = Pattern.compile(
        "<section\\b[^>]*\\bid\\s*=\\s*['\"]worship0?([0-9]+)['\"][^>]*>(.*?)</section>", HTML);
    private static final Pattern EVENT = tagged("div", "worship_list");
    private static final Pattern NAME = tagged("p", "worship-name");
    private static final Pattern TIME = tagged("p", "worship-time");
    private static final Pattern PLACE = tagged("p", "worship-place");

    static final class Entry {
        final String id, title, date, url;
        Entry(String id, String title, String date, String url) {
            this.id = id;
            this.title = title;
            this.date = date;
            this.url = url;
        }
    }

    static final class EntryPage {
        final List<Entry> entries;
        final boolean hasMore;
        EntryPage(List<Entry> entries, boolean hasMore) {
            this.entries = entries;
            this.hasMore = hasMore;
        }
    }

    enum NewspaperSection {
        EVENTS("교회 행사", "344r354"),
        TESTIMONIES("간증", "348r371"),
        SERMONS("설교", "346r362");

        final String label, url;
        private final String code;
        private final Pattern pages;

        NewspaperSection(String label, String code) {
            this.label = label;
            this.code = code;
            this.url = NEWSPAPER + code;
            this.pages = Pattern.compile("href\\s*=\\s*['\"]\\?pno=([0-9]{1,6})(?:&amp;|&)cd=" + code + "\\b", HTML);
        }
    }

    interface EntrySource { EntryPage read(int page) throws IOException; }

    static final class Archive {
        private final EntrySource source;
        private final List<Entry> entries = new ArrayList<>();
        private final Set<String> ids = new HashSet<>();
        private int sourcePage = 1;
        private boolean hasMore = true;

        Archive(EntrySource source) { this.source = source; }

        EntryPage read(int index, int size) throws IOException {
            int start = index * size;
            int end = start + size;
            while (hasMore && entries.size() < end) {
                EntryPage batch = source.read(sourcePage);
                int previousSize = entries.size();
                for (Entry entry : batch.entries)
                    if (ids.add(entry.id)) entries.add(entry);
                if (previousSize == entries.size() && batch.hasMore)
                    throw new IOException("The archive page did not advance");
                sourcePage++;
                hasMore = batch.hasMore;
            }
            int last = Math.min(end, entries.size());
            return new EntryPage(new ArrayList<>(entries.subList(Math.min(start, last), last)),
                hasMore || last < entries.size());
        }
    }

    static final class Group {
        final String title;
        final List<Event> events;
        Group(String title, List<Event> events) {
            this.title = title;
            this.events = events;
        }
    }

    static final class Event {
        final String name, time, place;
        Event(String name, String time, String place) {
            this.name = name;
            this.time = time;
            this.place = place;
        }
    }

    private ChurchGuideData() {}

    static EntryPage bulletins(int page) throws IOException {
        String html = readHtml(BULLETINS + "&pno=" + page);
        List<Entry> issues = new ArrayList<>();
        Matcher links = BULLETIN_LINK.matcher(html);
        if (links.find()) {
            do {
                String id = links.group(1);
                int start = links.end();
                boolean next = links.find();
                String card = html.substring(start, next ? links.start() : Math.min(start + 3500, html.length()));
                String title = field(TITLE, card);
                if (!title.isEmpty()) {
                    String year = field(YEAR, card);
                    if (!year.isEmpty() && !title.startsWith(year)) title = year + " " + title;
                    issues.add(new Entry(id, title, field(DATE, card), issueUrl(id)));
                }
                if (!next) break;
            } while (true);
        }
        if (issues.isEmpty() && page == 1) throw new IOException("Bulletin list is missing");
        return new EntryPage(issues, hasNextPage(PAGE_LINK, html, page));
    }

    static EntryPage news(int page) throws IOException {
        String html = readHtml(NEWS + "&pno=" + page);
        List<Entry> entries = new ArrayList<>();
        Matcher links = NEWS_LINK.matcher(html);
        if (links.find()) {
            do {
                String path = links.group(1).replace("&amp;", "&");
                String id = links.group(2);
                String title = plainText(links.group(3)).trim();
                int start = links.end();
                boolean next = links.find();
                int end = next ? links.start() : html.length();
                Matcher date = NEWS_DATE.matcher(html);
                date.region(start, Math.min(start + 400, end));
                if (!title.isEmpty())
                    entries.add(new Entry(id, title, date.find() ? date.group() : "", WEBSITE + path));
                if (!next) break;
            } while (true);
        }
        if (entries.isEmpty() && page == 1 && !html.contains("등록된 게시물이 없습니다"))
            throw new IOException("Community news list is missing");
        return new EntryPage(entries, hasNextPage(NEWS_PAGE_LINK, html, page));
    }

    static EntryPage newspaper(NewspaperSection section, int page) throws IOException {
        String html = readHtml(section.url + "&pno=" + page);
        List<Entry> entries = new ArrayList<>();
        Matcher articles = ARTICLE.matcher(html);
        while (articles.find()) {
            String row = articles.group(1);
            Matcher link = ARTICLE_LINK.matcher(row);
            if (!link.find() || !section.code.equals(link.group(1))) continue;
            String title = field(ARTICLE_TITLE, row);
            if (title.isEmpty()) continue;
            Matcher date = ARTICLE_DATE_PARTS.matcher(field(ARTICLE_DATE, row));
            String published = date.find() ? String.format(Locale.ROOT, "%s-%02d-%02d",
                date.group(1), Integer.parseInt(date.group(2)), Integer.parseInt(date.group(3))) : "";
            String id = link.group(2);
            entries.add(new Entry(id, title, published, section.url + "&mo=_view&seq=" + id));
        }
        if (entries.isEmpty() && !html.contains("등록된 게시물이 없습니다"))
            throw new IOException("Yonsei News listing is missing");
        return new EntryPage(entries, hasNextPage(section.pages, html, page));
    }

    static List<Entry> recentNewspaper(int limit) throws IOException {
        List<Entry> articles = new ArrayList<>();
        IOException unavailable = null;
        for (NewspaperSection section : NewspaperSection.values()) {
            try {
                articles.addAll(newspaper(section, 1).entries);
            } catch (IOException error) {
                unavailable = error;
            }
        }
        if (articles.isEmpty() && unavailable != null) throw unavailable;
        java.util.Collections.sort(articles, (a, b) -> {
            int date = b.date.compareTo(a.date);
            return date != 0 ? date : Long.compare(Long.parseLong(b.id), Long.parseLong(a.id));
        });
        List<Entry> latest = new ArrayList<>();
        Set<String> ids = new HashSet<>();
        for (Entry entry : articles) {
            if (latest.size() >= limit) break;
            if (ids.add(entry.id)) latest.add(entry);
        }
        return latest;
    }

    static String newspaperBody(String url) throws IOException {
        if (url == null || !url.startsWith("https://news.yonsei.or.kr/"))
            throw new IOException("Invalid newspaper article");
        String body = bodyText(readHtml(url), ARTICLE_BODY).replace("\uFFFC", "").trim();
        String prose = body.replaceFirst("^<\\s*사진\\s*설명\\s*>[^\\r\\n]*(?:\\r?\\n\\s*)?", "");
        return newsDisplayBody(prose.isEmpty() ? body : prose);
    }

    static String newspaperExcerpt(Entry article) throws IOException {
        return newspaperExcerpt(article.title, readHtml(article.url));
    }

    static String newspaperExcerpt(String title, String html) {
        String body = bodyText(html, ARTICLE_BODY).replace("\uFFFC", "").trim();
        String prose = body.replaceFirst("^<\\s*사진\\s*설명\\s*>[^\\r\\n]*(?:\\r?\\n\\s*)?", "");
        return newsExcerpt(title, prose.isEmpty() ? body : prose);
    }

    private static boolean hasNextPage(Pattern pattern, String html, int page) {
        Matcher navigation = pattern.matcher(html);
        while (navigation.find())
            if (Integer.parseInt(navigation.group(1)) > page) return true;
        return false;
    }

    static String issue(String id) throws IOException {
        return bodyText(readHtml(issueUrl(id)), BODY);
    }

    static String bulletinIssueDate(String title) {
        Matcher issueDate = BULLETIN_TITLE_DATE.matcher(title.replace('\u00a0', ' ').trim());
        return issueDate.matches() ? issueDate.group(1).replaceAll("\\s+", " ") : "";
    }

    static String bulletinHeading(String title) {
        String date = bulletinIssueDate(title);
        return date.isEmpty() ? title : date;
    }

    static String newsBody(String id) throws IOException {
        if (id == null || !id.matches("[0-9]{1,12}")) throw new IOException("Invalid community news item");
        return newsDisplayBody(bodyText(readHtml(NEWS + "&mo=_view&seq=" + id), NEWS_BODY));
    }

    static final class ArticlePiece {
        final String text;
        final String imageUrl;
        ArticlePiece(String text, String imageUrl) {
            this.text = text;
            this.imageUrl = imageUrl;
        }
    }

    static List<ArticlePiece> newsPieces(String id) throws IOException {
        if (id == null || !id.matches("[0-9]{1,12}")) throw new IOException("Invalid community news item");
        return articlePieces(readHtml(NEWS + "&mo=_view&seq=" + id), NEWS_BODY);
    }

    static List<ArticlePiece> newspaperPieces(String url) throws IOException {
        if (url == null || !url.startsWith("https://news.yonsei.or.kr/"))
            throw new IOException("Invalid newspaper article");
        return articlePieces(readHtml(url), ARTICLE_BODY);
    }

    private static final Pattern ARTICLE_IMAGE = Pattern.compile(
        "<img\\b[^>]*\\bsrc\\s*=\\s*['\"]([^'\"]+)['\"][^>]*>", HTML);

    private static List<ArticlePiece> articlePieces(String html, Pattern container) {
        String raw = innerHtml(html, container);
        List<ArticlePiece> pieces = new ArrayList<>();
        Matcher images = ARTICLE_IMAGE.matcher(raw);
        int cursor = 0;
        while (images.find()) {
            addArticleText(pieces, raw.substring(cursor, images.start()));
            String image = churchImage(images.group(1));
            if (image != null) pieces.add(new ArticlePiece(null, image));
            cursor = images.end();
        }
        addArticleText(pieces, raw.substring(cursor));
        return pieces;
    }

    private static void addArticleText(List<ArticlePiece> pieces, String html) {
        String text = plainText(html).replace('\u00a0', ' ')
            .replaceAll("(?m)^[ \\t]+$", "").replaceAll("\\n{3,}", "\n\n").trim();
        text = newsDisplayBody(text).replace("\uFFFC", "").trim();
        if (!text.isEmpty()) pieces.add(new ArticlePiece(text, null));
    }

    private static String churchImage(String src) {
        String url = PosterImages.absolute(src);
        if (url == null) return null;
        try {
            String host = new URL(url).getHost().toLowerCase(Locale.ROOT);
            if (!host.endsWith("yonsei.or.kr")) return null;
        } catch (Exception ignored) {
            return null;
        }
        String path = url.toLowerCase(Locale.ROOT);
        if (!path.contains(".jpg") && !path.contains(".jpeg") && !path.contains(".png") && !path.contains(".webp"))
            return null;
        return url;
    }

    static String newsDisplayTitle(String title) {
        return title.replaceAll("[\\p{Zs}\\s]+", " ").trim();
    }

    enum NewsTopic {
        CONDOLENCE("조의|부고|소천|별세|장례|빈소\\s*[:：]|발인\\s*[:：]|고인\\s*[:：]"),
        WEDDING("결혼|혼례|혼인|웨딩|혼주\\s*[:：]"),
        BIRTH("출산|득남|득녀|순산"),
        BUSINESS("개업|창업|개점|이전\\s*감사\\s*예배"),
        OTHER(null);

        final Pattern signal;
        NewsTopic(String signal) { this.signal = signal == null ? null : Pattern.compile(signal); }
    }

    static NewsTopic newsTopic(String title, String body) {
        for (NewsTopic topic : NewsTopic.values())
            if (topic.signal != null && topic.signal.matcher(title).find()) return topic;
        // ponytail: Several official titles only describe a family relationship.
        // Use the start of the announcement, before incidental details and names.
        String opening = body.substring(0, Math.min(body.length(), 320));
        for (NewsTopic topic : NewsTopic.values())
            if (topic.signal != null && topic.signal.matcher(opening).find()) return topic;
        return NewsTopic.OTHER;
    }

    private static String newsDisplayBody(String body) {
        return body.replaceAll("\\*\\*([^*\\r\\n]+)\\*\\*", "$1");
    }

    private static final Pattern NEWS_PREVIEW_FIELD = Pattern.compile(
        "(?m)^[ \\t]*(빈소|발인|(?:예식[ \\t]*)?일시|(?:예식[ \\t]*)?장소)[ \\t]*[:：][ \\t]*([^\\r\\n]+)");

    static String homeNewsExcerpt(String title, String body, NewsTopic topic) {
        boolean condolence = topic == NewsTopic.CONDOLENCE;
        if (!condolence && topic != NewsTopic.WEDDING) return newsExcerpt(title, body);
        String first = "", second = "";
        Matcher field = NEWS_PREVIEW_FIELD.matcher(newsDisplayBody(body));
        while (field.find() && (first.isEmpty() || second.isEmpty())) {
            String label = field.group(1);
            String value = field.group(2).trim();
            if (value.isEmpty()) continue;
            if (first.isEmpty() && (condolence ? label.equals("빈소") : label.endsWith("일시")))
                first = label + " " + value;
            if (second.isEmpty() && (condolence ? label.equals("발인") : label.endsWith("장소")))
                second = label + " " + value;
        }
        if (first.isEmpty() && second.isEmpty()) return newsExcerpt(title, body);
        return first.isEmpty() ? second : second.isEmpty() ? first : first + "\n" + second;
    }

    static String newsExcerpt(String title, String body) {
        String[] lines = body.split("\n", 2);
        String first = newsDisplayTitle(lines[0]);
        title = newsDisplayTitle(title);
        String heading = title.replaceFirst("^\\d+\\.\\s*", "");
        if (first.equals(title) || first.equals(heading)) body = lines.length > 1 ? lines[1] : "";
        String excerpt = newsDisplayTitle(newsDisplayBody(body));
        int limit = 120;
        if (excerpt.codePointCount(0, excerpt.length()) <= limit) return excerpt;
        return excerpt.substring(0, excerpt.offsetByCodePoints(0, limit)).trim() + "…";
    }

    private static String bodyText(String html, Pattern container) {
        return plainText(innerHtml(html, container)).replace('\u00a0', ' ')
            .replaceAll("(?m)^[ \\t]+$", "").replaceAll("\\n{3,}", "\n\n").trim();
    }

    private static String innerHtml(String html, Pattern container) {
        Matcher content = container.matcher(html);
        if (!content.find()) return "";
        Matcher tags = DIV.matcher(html);
        tags.region(content.end(), html.length());
        int depth = 1;
        while (tags.find()) {
            depth += tags.group(1).isEmpty() ? 1 : -1;
            if (depth == 0) return html.substring(content.end(), tags.start());
        }
        return "";
    }

    static List<Group> worship() throws IOException {
        String html = readHtml(WORSHIP);
        List<Group> groups = new ArrayList<>();
        Matcher selector = WORSHIP_SELECTOR.matcher(html);
        if (!selector.find()) throw new IOException("Worship categories are missing");
        Matcher choices = OPTION.matcher(selector.group(1));
        while (choices.find()) {
            String sectionId = choices.group(1);
            Matcher sections = SECTION.matcher(html);
            while (sections.find()) {
                if (!sectionId.equals(sections.group(1))) continue;
                List<Event> events = new ArrayList<>();
                Matcher rows = EVENT.matcher(sections.group(2));
                while (rows.find()) {
                    String row = rows.group(1);
                    String name = field(NAME, row);
                    String time = field(TIME, row);
                    String place = field(PLACE, row);
                    if (!time.isEmpty() || !place.isEmpty()) events.add(new Event(name, time, place));
                }
                if (!events.isEmpty()) groups.add(new Group(plainText(choices.group(2)).trim(), events));
                break;
            }
        }
        if (groups.isEmpty()) throw new IOException("Worship schedule is missing");
        return groups;
    }

    private static String issueUrl(String id) throws IOException {
        if (id == null || !id.matches("[0-9]{1,12}")) throw new IOException("Invalid bulletin issue");
        return BULLETINS + "&mo=_view&seq=" + id;
    }

    static ExecutorService fetches() {
        return FETCHES;
    }

    private static String readHtml(String address) throws IOException {
        String cached = HTML_CACHE.get(address);
        if (cached != null) return cached;
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        fetch(address, bytes);
        String html = new String(bytes.toByteArray(), StandardCharsets.UTF_8)
            .replaceAll("(?s)<!--.*?-->", "");
        HTML_CACHE.put(address, html);
        return html;
    }

    private static void fetch(String address, OutputStream output) throws IOException {
        String current = address;
        for (int hop = 0; hop < 4; hop++) {
            HttpURLConnection connection = (HttpURLConnection) new URL(current).openConnection();
            connection.setInstanceFollowRedirects(false);
            connection.setConnectTimeout(7000);
            connection.setReadTimeout(10000);
            connection.setRequestProperty("User-Agent", "YonseiChurchMobile/1.0 Android");
            connection.setRequestProperty("Accept", "text/html,application/xhtml+xml");
            try {
                int response = connection.getResponseCode();
                if (response == HttpURLConnection.HTTP_MOVED_PERM
                    || response == HttpURLConnection.HTTP_MOVED_TEMP
                    || response == HttpURLConnection.HTTP_SEE_OTHER
                    || response == 307 || response == 308) {
                    String location = connection.getHeaderField("Location");
                    if (location == null || location.isEmpty())
                        throw new IOException("Church server HTTP " + response);
                    URL next = new URL(new URL(current), location);
                    String host = next.getHost() == null ? "" : next.getHost().toLowerCase(Locale.ROOT);
                    if (!"https".equalsIgnoreCase(next.getProtocol()) || !host.endsWith("yonsei.or.kr"))
                        throw new IOException("Church server HTTP " + response);
                    current = next.toString();
                    continue;
                }
                if (response != HttpURLConnection.HTTP_OK)
                    throw new IOException("Church server HTTP " + response);
                if (connection.getContentLength() > HTML_LIMIT) throw new IOException("Church document is too large");
                try (InputStream input = connection.getInputStream()) {
                    byte[] buffer = new byte[8192];
                    int total = 0;
                    int count;
                    while ((count = input.read(buffer)) != -1) {
                        if ((total += count) > HTML_LIMIT) throw new IOException("Church document is too large");
                        output.write(buffer, 0, count);
                    }
                }
                return;
            } finally {
                connection.disconnect();
            }
        }
        throw new IOException("Church server HTTP 302");
    }

    private static Pattern tagged(String tag, String className) {
        return Pattern.compile("<" + tag + "\\b[^>]*\\bclass\\s*=\\s*['\"][^'\"]*\\b"
            + className + "\\b[^'\"]*['\"][^>]*>(.*?)</" + tag + ">", HTML);
    }

    private static String field(Pattern pattern, String html) {
        Matcher match = pattern.matcher(html);
        return match.find() ? plainText(match.group(1)).replaceAll("[\\s\\u00a0]+", " ").trim() : "";
    }

    @SuppressWarnings("deprecation")
    private static String plainText(String html) {
        return Html.fromHtml(html.replaceAll("(?is)<(script|style)\\b[^>]*>.*?</\\1>", "")).toString();
    }
}
