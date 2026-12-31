import '../widgets/mini_player_dock.dart';
import '../widgets/logos_motion.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/sermon_ai.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';

class _LectureNoteChoice {
  const _LectureNoteChoice(this.videoId, this.title, this.text);
  final String videoId;
  final String title;
  final String text;
}

List<_LectureNoteChoice> _loadLectureNotes(BuildContext context) {
  final state = AppStateScope.of(context);
  return [
    for (final b in state.bookmarks)
      if (AppState.isBibleCollegeNote(b) && b.memo.trim().isNotEmpty)
        _LectureNoteChoice(
          b.videoKey.substring(AppState.bibleCollegeNotePrefix.length),
          b.video.title.isEmpty ? '성경대학 강의' : b.video.title,
          b.memo,
        ),
  ];
}

/// 5.26.207: pick a saved 성경대학 lecture note, then open summary + 5-question quiz.
class BibleCollegeQuizPickerScreen extends StatelessWidget {
  const BibleCollegeQuizPickerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final notes = _loadLectureNotes(context);
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '성경대학 요약 · 복습 퀴즈',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: notes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '아직 저장한 성경대학 필기가 없어요.\n강의를 보면서 내 필기를 적으면 여기에서 요약과 퀴즈를 만들 수 있어요.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.secondary, height: 1.5),
                      ),
                    ),
                  )
                : ListView.separated(
                    key: const ValueKey('bible-quiz-note-list'),
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
                    itemCount: notes.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final n = notes[i];
                      return SanctuaryCard(
                        child: ListTile(
                          key: ValueKey('bible-quiz-note-${n.videoId}'),
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.quiz_rounded, color: c.accent),
                          title: Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${n.text.trim().length}자 필기'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => BibleCollegeQuizScreen(title: n.title, sourceText: n.text),
                            ),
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

/// 5.26.207: lecture summary + interactive 5-question review quiz.
class BibleCollegeQuizScreen extends StatefulWidget {
  const BibleCollegeQuizScreen({super.key, required this.title, required this.sourceText});
  final String title;
  final String sourceText;

  @override
  State<BibleCollegeQuizScreen> createState() => _BibleCollegeQuizScreenState();
}

class _BibleCollegeQuizScreenState extends State<BibleCollegeQuizScreen> {
  late final LectureQuiz _quiz = buildLectureQuiz(widget.sourceText, title: widget.title);
  late final QuizSession _session = QuizSession(_quiz.questions);

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final hasQuiz = _quiz.questions.isNotEmpty;
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '강의 요약 · 복습 퀴즈',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                        ),
                        const SizedBox(height: 12),
                        SanctuaryCard(
                          key: const ValueKey('bible-quiz-summary'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('강의 요약', style: TextStyle(fontWeight: FontWeight.w800, color: c.accent)),
                              const SizedBox(height: 8),
                              if (_quiz.summary.isEmpty)
                                Text('요약할 만큼 필기가 길지 않아요.', style: TextStyle(color: c.secondary))
                              else
                                for (var i = 0; i < _quiz.summary.length; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Text(
                                      '${i + 1}. ${_quiz.summary[i]}',
                                      style: TextStyle(fontSize: 14.5, height: 1.5, color: c.ink),
                                    ),
                                  ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (!hasQuiz)
                          SanctuaryCard(
                            child: Text(
                              '퀴즈를 만들 만큼 필기 내용이 충분하지 않아요. 필기를 조금 더 적어 주세요.',
                              style: TextStyle(color: c.secondary),
                            ),
                          )
                        else if (_session.finished)
                          SanctuaryCard(
                            key: const ValueKey('bible-quiz-score'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                RollingNumberText(
                                  '복습 결과: ${_session.total}문제 중 ${_session.correct}문제 정답',
                                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                                ),
                                const SizedBox(height: 10),
                                for (var i = 0; i < _session.results.length; i++)
                                  Text(
                                    '${i + 1}번 ${_session.results[i] ? '정답' : '오답'} · ${_quiz.questions[i].explanation}',
                                    style: TextStyle(fontSize: 13, height: 1.5, color: c.secondary),
                                  ),
                                const SizedBox(height: 12),
                                FilledButton(
                                  key: const ValueKey('bible-quiz-restart'),
                                  onPressed: () => setState(_session.restart),
                                  child: const Text('다시 풀기'),
                                ),
                              ],
                            ),
                          )
                        else
                          _questionCard(c),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _questionCard(LogosColors c) {
    final q = _session.current;
    final last = _session.index + 1 >= _session.total;
    return SanctuaryCard(
      key: const ValueKey('bible-quiz-question'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '문제 ${_session.index + 1} / ${_session.total} · ${q.kind == QuizKind.ox ? 'OX' : '객관식'}',
            style: TextStyle(fontWeight: FontWeight.w800, color: c.accent),
          ),
          const SizedBox(height: 8),
          Text(q.prompt, style: TextStyle(fontSize: 15, height: 1.5, color: c.ink)),
          const SizedBox(height: 10),
          for (var i = 0; i < q.choices.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: OutlinedButton(
                key: ValueKey('bible-quiz-choice-$i'),
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  backgroundColor: _choiceColor(c, q, i),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                onPressed: _session.checked ? null : () => setState(() => _session.select(i)),
                child: Text(
                  q.kind == QuizKind.ox ? q.choices[i] : '${i + 1}) ${q.choices[i]}',
                  style: TextStyle(
                    color: c.ink,
                    fontWeight: _session.selected == i ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          if (_session.checked) ...[
            const SizedBox(height: 6),
            PulseOnChange(
              trigger: _session.results.last ? _session.results.length : null,
              child: Text(
              _session.results.last ? '정답이에요!' : '아쉬워요. 정답은 ${q.choices[q.answerIndex]}',
              key: const ValueKey('bible-quiz-feedback'),
              style: TextStyle(fontWeight: FontWeight.w800, color: _session.results.last ? c.green : c.liveDot),
            ),
            ),
            const SizedBox(height: 4),
            Text(q.explanation, style: TextStyle(fontSize: 13, height: 1.5, color: c.secondary)),
          ],
          const SizedBox(height: 10),
          if (!_session.checked)
            FilledButton(
              key: const ValueKey('bible-quiz-check'),
              onPressed: _session.selected == null ? null : () => setState(_session.check),
              child: const Text('정답 확인'),
            )
          else
            FilledButton(
              key: const ValueKey('bible-quiz-next'),
              onPressed: () => setState(_session.next),
              child: Text(last ? '결과 보기' : '다음 문제'),
            ),
        ],
      ),
    );
  }

  Color? _choiceColor(LogosColors c, QuizQuestion q, int i) {
    if (_session.checked) {
      if (i == q.answerIndex) return c.green.withValues(alpha: 0.18);
      if (i == _session.selected) return c.liveDot.withValues(alpha: 0.16);
      return null;
    }
    if (_session.selected == i) return c.accent.withValues(alpha: 0.16);
    return null;
  }
}
