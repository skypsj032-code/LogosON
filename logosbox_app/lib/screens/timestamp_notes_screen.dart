import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../services/timestamp_note_service.dart';
import '../theme/logos_tokens.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';

/// 5.26.210: opens the saved timestamp memo list (보관함 · 더보기 entry).
Future<void> openTimestampNotesScreen(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => const TimestampNotesScreen()),
  );
}

Future<String?> _promptMemo(
  BuildContext context, {
  required String title,
  String initial = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _MemoEditDialog(title: title, initial: initial),
  );
}

class _MemoEditDialog extends StatefulWidget {
  const _MemoEditDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_MemoEditDialog> createState() => _MemoEditDialogState();
}

class _MemoEditDialogState extends State<_MemoEditDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('timestamp-note-edit-field'),
        controller: _ctrl,
        autofocus: true,
        maxLength: 200,
        minLines: 1,
        maxLines: 4,
        decoration: const InputDecoration(hintText: '메모 내용'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(
          key: const ValueKey('timestamp-note-edit-save'),
          onPressed: () => Navigator.pop(context, _ctrl.text),
          child: const Text('저장'),
        ),
      ],
    );
  }
}

/// 5.26.210: player 더보기 sheet → add / edit / delete memos at the current time.
Future<void> showTimestampNoteSheet(
  BuildContext context, {
  required VideoItem video,
  required int Function() positionMs,
  bool audioOnly = false,
}) async {
  final service = TimestampNoteService.instance;
  await service.load();
  if (!context.mounted) return;
  final memoCtrl = TextEditingController();
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final c = sheetContext.logos;
      return StatefulBuilder(
        builder: (sheetContext, refresh) {
          final items = service.notesFor(video);
          Future<void> addNow() async {
            final pos = positionMs();
            await service.add(video, pos, memo: memoCtrl.text, audioOnly: audioOnly);
            memoCtrl.clear();
            if (sheetContext.mounted) refresh(() {});
          }

          Future<void> edit(TimestampNote note) async {
            final next = await _promptMemo(sheetContext, title: '타임스탬프 메모 수정', initial: note.memo);
            if (next == null) return;
            await service.updateMemo(note.id, next);
            if (sheetContext.mounted) refresh(() {});
          }

          Future<void> remove(TimestampNote note) async {
            final ok = await confirmDelete(
              sheetContext,
              title: '이 타임스탬프 메모를 삭제할까요?',
              confirmKey: const ValueKey('timestamp-note-delete-confirm'),
            );
            if (!ok) return;
            await service.remove(note.id);
            if (sheetContext.mounted) refresh(() {});
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
              child: SingleChildScrollView(
                key: const ValueKey('timestamp-note-sheet'),
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 4, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '타임스탬프 메모',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('timestamp-note-sheet-close'),
                            tooltip: '닫기',
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    TextField(
                      key: const ValueKey('timestamp-note-field'),
                      controller: memoCtrl,
                      maxLength: 200,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        hintText: '이 시점에 남길 메모',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    AnimatedBuilder(
                      animation: AppStateScope.of(context).playback,
                      builder: (_, _) => FilledButton.icon(
                        key: const ValueKey('timestamp-note-add'),
                        onPressed: () => unawaited(addNow()),
                        icon: const Icon(Icons.add_location_alt_outlined),
                        label: Text('현재 시점에 메모 추가 (${formatDurationMs(positionMs())})'),
                        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          '이 영상에 남긴 타임스탬프 메모가 없어요.',
                          style: TextStyle(fontSize: 13.5, color: c.secondary),
                        ),
                      )
                    else
                      for (final note in items)
                        Builder(builder: (itemCtx) {
                          final compactRow = MediaQuery.sizeOf(itemCtx).width < 360 &&
                              MediaQuery.textScalerOf(itemCtx).scale(14) / 14 >= 1.4;
                          final actions = <Widget>[
                            IconButton(
                              key: ValueKey('timestamp-note-edit-${note.id}'),
                              tooltip: '수정',
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => unawaited(edit(note)),
                            ),
                            IconButton(
                              key: ValueKey('timestamp-note-delete-${note.id}'),
                              tooltip: '삭제',
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => unawaited(remove(note)),
                            ),
                          ];
                          void jumpNote() {
                            Navigator.pop(sheetContext);
                            final playback = AppStateScope.of(context).playback;
                            if (playback.currentVideo?.url == video.url) {
                              unawaited(playback.seekTo(Duration(milliseconds: note.positionMs)));
                            }
                          }
                          if (compactRow) {
                            return InkWell(
                              key: ValueKey('timestamp-note-row-${note.id}'),
                              borderRadius: BorderRadius.circular(12),
                              onTap: jumpNote,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      formatDurationMs(note.positionMs),
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.accent),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(note.memo.isEmpty ? '메모 없음' : note.memo, maxLines: 3),
                                    Wrap(spacing: 4, children: actions),
                                  ],
                                ),
                              ),
                            );
                          }
                          return ListTile(
                            key: ValueKey('timestamp-note-row-${note.id}'),
                            minTileHeight: 48,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                            leading: Text(
                              formatDurationMs(note.positionMs),
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.accent),
                            ),
                            title: Text(note.memo.isEmpty ? '메모 없음' : note.memo, maxLines: 3),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: actions,
                            ),
                            onTap: jumpNote,
                          );
                        }),
                    TextButton.icon(
                      key: const ValueKey('timestamp-note-open-all'),
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        unawaited(openTimestampNotesScreen(context));
                      },
                      icon: const Icon(Icons.list_alt_rounded),
                      label: const Text('저장된 타임스탬프 메모 전체 보기'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// 5.26.210: all saved timestamp memos; tapping one jumps to that video moment.
class TimestampNotesScreen extends StatefulWidget {
  const TimestampNotesScreen({super.key});

  @override
  State<TimestampNotesScreen> createState() => _TimestampNotesScreenState();
}

class _TimestampNotesScreenState extends State<TimestampNotesScreen> {
  final TimestampNoteService _service = TimestampNoteService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_service.load());
  }

  Future<void> _edit(TimestampNote note) async {
    final next = await _promptMemo(context, title: '타임스탬프 메모 수정', initial: note.memo);
    if (next == null) return;
    await _service.updateMemo(note.id, next);
  }

  Future<void> _remove(TimestampNote note) async {
    final ok = await confirmDelete(
      context,
      title: '이 타임스탬프 메모를 삭제할까요?',
      confirmKey: const ValueKey('timestamp-note-delete-confirm'),
    );
    if (ok) await _service.remove(note.id);
  }

  void _jump(TimestampNote note) {
    unawaited(openPlaybackScreen(
      context,
      note.video,
      audioOnly: note.audioOnly,
      startAtMs: note.positionMs,
      ignoreResume: true,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(title: '타임스탬프 메모', onBack: () => Navigator.of(context).maybePop()),
          Expanded(
            child: AnimatedBuilder(
              animation: _service,
              builder: (context, _) {
                final notes = _service.notes;
                if (notes.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '저장된 타임스탬프 메모가 없어요.\n플레이어 더보기에서 ’타임스탬프 메모’를 눌러 남겨 보세요.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, color: c.secondary),
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  key: const ValueKey('timestamp-note-list'),
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
                  itemCount: notes.length,
                  itemBuilder: (context, i) {
                    final note = notes[i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SanctuaryCard(
                        key: ValueKey('timestamp-note-card-${note.id}'),
                        onTap: () => _jump(note),
                        child: Row(
                          children: [
                            Text(
                              formatDurationMs(note.positionMs),
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.accent),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(note.video.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
                                  const SizedBox(height: 2),
                                  Text(note.memo.isEmpty ? '메모 없음' : note.memo,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12.5, color: c.secondary)),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '수정',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => unawaited(_edit(note)),
                            ),
                            IconButton(
                              key: ValueKey('timestamp-note-list-delete-${note.id}'),
                              tooltip: '삭제',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => unawaited(_remove(note)),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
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
