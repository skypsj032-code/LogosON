import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/sermon_ai.dart';
import '../services/stt_transcript_store.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'sermon_review_screen.dart';
import 'stt_transcript_screen.dart';

/// 5.26.207: unified full-text search across saved STT transcripts and review notes.
class TranscriptSearchScreen extends StatefulWidget {
  const TranscriptSearchScreen({super.key});

  @override
  State<TranscriptSearchScreen> createState() => _TranscriptSearchScreenState();
}

class _TranscriptSearchScreenState extends State<TranscriptSearchScreen> {
  final TextEditingController _query = TextEditingController();
  List<TranscriptSearchDoc> _docs = const [];
  Map<String, String> _titles = const {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stt = await SttTranscriptStore.open();
      final reviews = await SermonReviewStore.open();
      final docs = <TranscriptSearchDoc>[];
      final titles = <String, String>{};
      for (final t in stt.loadAllTranscripts().values) {
        titles[t.recordingUri] = t.recordingTitle;
        docs.add(TranscriptSearchDoc(
          recordingUri: t.recordingUri,
          title: t.recordingTitle,
          text: t.text,
          source: '받아쓰기',
          durationSeconds: t.durationMs > 0 ? t.durationMs ~/ 1000 : null,
        ));
      }
      for (final n in reviews.loadAll().values) {
        titles.putIfAbsent(n.recordingUri, () => n.title);
        docs.add(TranscriptSearchDoc(
          recordingUri: n.recordingUri,
          title: n.title,
          text: n.searchableText,
          source: '복습 노트',
        ));
      }
      if (!mounted) return;
      setState(() {
        _docs = docs;
        _titles = titles;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '저장된 설교 원고와 복습 노트를 불러오지 못했어요.';
      });
    }
  }

  Future<void> _openHit(TranscriptSearchHit hit) async {
    final title = _titles[hit.recordingUri] ?? hit.title;
    if (hit.seconds != null) {
      await openSavedRecordingAt(
        context,
        uri: hit.recordingUri,
        title: title,
        seconds: hit.seconds!,
      );
      return;
    }
    if (hit.source == '복습 노트') {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => SermonReviewScreen(recordingUri: hit.recordingUri, recordingTitle: title),
        ),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SttTranscriptScreen(
          recordingUri: hit.recordingUri,
          recordingTitle: title,
          recordedAtSeconds: 0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final q = _query.text.trim();
    final hits = searchTranscripts(_docs, q);
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '설교 원고 통합 검색',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              key: const ValueKey('transcript-search-field'),
              controller: _query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: '저장된 설교 원고·복습 노트에서 찾기',
                border: const OutlineInputBorder(),
                suffixIcon: q.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '검색어 지우기',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(_query.clear),
                      ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const SanctuaryVideoListSkeleton(count: 3)
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: c.secondary, height: 1.5),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                key: const ValueKey('transcript-search-retry'),
                                onPressed: _load,
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: const Text('다시 시도'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _docs.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            '아직 저장된 설교 원고나 복습 노트가 없어요.\n보관함에서 녹음을 받아쓰기하면 여기에서 찾을 수 있어요.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: c.secondary, height: 1.5),
                          ),
                        ),
                      )
                    : q.isEmpty
                        ? Center(
                            child: Text(
                              '저장된 원고와 복습 노트 ${_docs.length}개에서 검색해요.',
                              style: TextStyle(color: c.secondary),
                            ),
                          )
                        : hits.isEmpty
                            ? Center(
                                child: Text('검색 결과가 없어요.\n다른 단어나 더 짧은 검색어로 찾아보세요.', textAlign: TextAlign.center, style: TextStyle(color: c.secondary)),
                              )
                            : ListView.separated(
                                key: const ValueKey('transcript-search-results'),
                                padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
                                itemCount: hits.length,
                                separatorBuilder: (_, _) => const SizedBox(height: 8),
                                itemBuilder: (_, i) {
                                  final h = hits[i];
                                  final s = h.snippet;
                                  final a = h.matchStart.clamp(0, s.length);
                                  final b = h.matchEnd.clamp(a, s.length);
                                  return SanctuaryCard(
                                    key: ValueKey('transcript-search-hit-$i'),
                                    child: InkWell(
                                      onTap: () => _openHit(h),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  h.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(fontWeight: FontWeight.w800, color: c.ink),
                                                ),
                                              ),
                                              Text(h.source, style: TextStyle(fontSize: 12, color: c.tertiary)),
                                              if (h.seconds != null) ...[
                                                const SizedBox(width: 6),
                                                Icon(Icons.play_arrow_rounded, size: 16, color: c.accent),
                                                Text(
                                                  formatTimestamp(h.seconds!),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: c.accent,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text.rich(
                                            TextSpan(
                                              style: TextStyle(fontSize: 13.5, height: 1.5, color: c.secondary),
                                              children: [
                                                TextSpan(text: s.substring(0, a)),
                                                TextSpan(
                                                  text: s.substring(a, b),
                                                  style: TextStyle(
                                                    color: c.ink,
                                                    fontWeight: FontWeight.w800,
                                                    backgroundColor: c.accent.withValues(alpha: 0.22),
                                                  ),
                                                ),
                                                TextSpan(text: s.substring(b)),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
          ),
        ],
      ),
    ),
    );
  }
}
