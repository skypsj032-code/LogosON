import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';

enum _LibraryFilter {
  all('전체'),
  resume('이어보기'),
  video('저장 영상'),
  audio('저장 음성');

  const _LibraryFilter(this.label);

  final String label;
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _LibraryFilter _filter = _LibraryFilter.all;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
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
                      if (showOffline) ...[
                        const SanctuarySectionHeader(
                          title: '저장된 녹화 · 오프라인 파일',
                          compact: true,
                        ),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  SanctuaryIconTile(
                                    icon: _filter == _LibraryFilter.audio
                                        ? Icons.mic_rounded
                                        : Icons.folder_copy_rounded,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      state.capabilities
                                              .supportsBackgroundRecording
                                          ? '저장된 파일 목록을 불러오는 중'
                                          : '로컬 녹화·오프라인 보관함 (2단계 연결 예정)',
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: c.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '현재는 1단계 독립 Flutter 앱(탐색 · 재생 · 이어보기 · 교회 안내)이며, 오프라인 다운로드 · 녹화 보관함 · 파형 구간 편집은 Android 네이티브 엔진 브릿지(2단계)에서 연결됩니다.',
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                  color: c.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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
