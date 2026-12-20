import 'package:flutter/services.dart';
import 'phone_features.dart';
import 'live_alarm.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';
import 'local_saved_media.dart';

enum _LibraryFilter {
  all('전체'),
  resume('이어보기'),
  video('저장 영상'),
  audio('저장 음성');

  const _LibraryFilter(this.label);

  final String label;
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.active = true});
  final bool active;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> with WidgetsBindingObserver {
  static const _updates = MethodChannel('logoson/saved-media');
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updates.setMethodCallHandler((call) async {
      if (call.method == 'changed' && mounted && _visible) _reload();
      return null;
    });
  }

  void _reload() {
    final next = AppStateScope.of(context).nativeBridge.listRecordings();
    setState(() => _local = next);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _visible) _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updates.setMethodCallHandler(null);
    super.dispose();
  }

  _LibraryFilter _filter = _LibraryFilter.all;
  Future<List<Map<Object?, Object?>>?>? _local;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final visible = widget.active && (ModalRoute.isCurrentOf(context) ?? true);
    if (visible && !_visible) _local = state.nativeBridge.listRecordings();
    _visible = visible;
    final c = context.logos;
    final resumeList = state.sortedResumeList;

    final showResume =
        _filter == _LibraryFilter.all || _filter == _LibraryFilter.resume;
    final showOffline =
        _filter != _LibraryFilter.resume;

    return Column(
      children: [
        const SanctuaryHeader(title: '보관함'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (state.capabilities.sdkInt >= 26) Row(children: [
                          TextButton.icon(onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(builder: (_) => ScheduleList(live: state.capabilities.sdkInt >= 29))),
                            icon: const Icon(Icons.alarm), label: const Text('예약 관리')),
                        TextButton(onPressed: () => phonePage(context, 'library'),
                          child: const Text('파일 관리')),
                        const Spacer(),
                        IconButton(tooltip: '저장 파일 새로고침', icon: const Icon(Icons.refresh),
                          onPressed: () => setState(() => _local = state.nativeBridge.listRecordings())),
                      ]),
                      SanctuarySegmentBar<_LibraryFilter>(
                        options: _LibraryFilter.values
                            .map(
                              (f) => SanctuarySegmentOption(
                                value: f,
                                label: f.label,
                              ),
                            )
                            .toList(growable: false),
                        selected: _filter,
                        onChanged: (next) => setState(() => _filter = next),
                      ),
                      const SizedBox(height: 14),
                      if (showResume) ...[
                        SanctuarySectionHeader(
                          title: '이어보기 (${resumeList.length})',
                          compact: true,
                          actionLabel: resumeList.isEmpty ? null : '전체 삭제',
                          onAction: resumeList.isEmpty
                              ? null
                              : state.clearResumeHistory,
                        ),
                        if (resumeList.isEmpty)
                          SanctuaryCard(
                            child: Text(
                              '시청하던 말씀을 잠시 멈추면 이곳에 이어보기 기록이 저장됩니다.',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: c.secondary,
                              ),
                            ),
                          )
                        else
                          ...resumeList.map(
                            (record) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: SanctuaryCard(
                                onTap: () => openPlaybackScreen(
                                  context,
                                  record.toVideoItem(),
                                  audioOnly: record.audioOnly,
                                  startAtMs: record.positionMs,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 72,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: c.surfaceMuted,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: c.cardBorder),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: record.thumbnail.isNotEmpty
                                          ? Image.network(
                                              record.thumbnail,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) => Icon(
                                                Icons.play_arrow_rounded,
                                                color: c.secondary,
                                              ),
                                            )
                                          : Icon(
                                              record.audioOnly
                                                  ? Icons.headphones_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: c.secondary,
                                            ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            record.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                              color: c.ink,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              SanctuaryStatusBadge(
                                                label: record.durationMs > 0
                                                    ? '${formatDurationMs(record.positionMs)} / ${formatDurationMs(record.durationMs)}'
                                                    : formatDurationMs(
                                                        record.positionMs,
                                                      ),
                                                highlighted: true,
                                              ),
                                              if (record.date.isNotEmpty) ...[
                                                const SizedBox(width: 8),
                                                Flexible(
                                                  child: Text(
                                                    record.date,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: c.tertiary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () =>
                                          state.removeResume(record.key),
                                      tooltip: '삭제',
                                      icon: Icon(
                                        Icons.close_rounded,
                                        size: 19,
                                        color: c.tertiary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                      if (showOffline)
                        FutureBuilder<List<Map<Object?, Object?>>?>(
                          future: _local,
                          builder: (_, result) {
                            final rows = (result.data ?? const <Map<Object?, Object?>>[])
                                .where((row) {
                                  final kind = row['kind'];
                                  return _filter == _LibraryFilter.video ? kind == 'video'
                                      : _filter == _LibraryFilter.audio ? kind == 'audio'
                                      : kind == 'audio' || kind == 'video';
                                }).toList();
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SanctuarySectionHeader(
                                  title: '저장된 녹화·녹음',
                                  compact: true,
                                  actionLabel: '새로고침',
                                  onAction: () => setState(() => _local = state.nativeBridge.listRecordings()),
                                ),
                                if (result.connectionState != ConnectionState.done)
                                  const Text('저장 파일을 불러오는 중…')
                                else if (result.hasError)
                                  const Text('저장 파일을 불러오지 못했어요.')
                                else if (result.data == null)
                                  const Text('이 기기에서는 저장 파일을 볼 수 없어요.')
                                else if (rows.isEmpty)
                                  const Text('저장된 녹화·녹음이 없어요.'),
                                for (final row in rows)
                                  ListTile(
                                    leading: Icon(row['kind'] == 'video' ? Icons.videocam : Icons.headphones),
                                    title: Text(row['name']?.toString() ?? '저장 파일'),
                                    subtitle: (row['bytes'] as int? ?? 0) > 0
                                        ? Text('${((row['bytes'] as int) / 1048576).toStringAsFixed(1)} MB')
                                        : null,
                                    trailing: PopupMenuButton<String>(
                                      tooltip: '파일 작업',
                                      onSelected: (page) async {
                                        final uri = Uri.tryParse(row['uri']?.toString() ?? '');
                                        if (uri == null || uri.scheme != 'content') return;
                                        if (page == 'notebookSaved') {
                                          final confirmed = await showDialog<bool>(
                                            context: context,
                                            builder: (dialog) => AlertDialog(
                                              title: const Text('NotebookLM으로 보내기'),
                                              content: Text("${row['name']} 파일을 NotebookLM으로 보낼까요?"),
                                              actions: [
                                                TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('취소')),
                                                TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('보내기')),
                                              ],
                                            ),
                                          );
                                          if (confirmed != true || !context.mounted) return;
                                        }
                                        await phonePage(context, page, uri: uri, title: row['name']?.toString());
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(value: 'renameSaved', child: Text('이름 변경')),
                                        PopupMenuItem(value: 'shareSaved', child: Text('공유')),
                                        PopupMenuItem(value: 'notebookSaved', child: Text('NotebookLM으로 보내기')),
                                      ],
                                    ),
                                    onTap: () async {
                                      final uri = Uri.tryParse(row['uri']?.toString() ?? '');
                                      if (uri == null || uri.scheme != 'content' ||
                                          !{'media', 'yonsei_church.yonsei.tv.mod.savedmedia'}.contains(uri.authority)) {
                                        return;
                                      }
                                      await state.playback.stop();
                                      if (!context.mounted) return;
                                      await Navigator.of(context).push<void>(MaterialPageRoute(
                                        builder: (_) => LocalSavedMedia(uri: uri,
                                          title: row['name']?.toString() ?? '저장 파일',
                                          video: row['kind'] == 'video'),
                                      ));
                                      if (mounted) setState(() => _local = state.nativeBridge.listRecordings());
                                    },
                                  ),
                              ],
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
