import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dart:async';

import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'phone_features.dart';

@immutable
class NotebookExportItem {
  const NotebookExportItem({
    required this.id,
    required this.title,
    required this.url,
    this.subtitle = '',
  });

  final String id;
  final String title;
  final String url;
  final String subtitle;
}

String formatNotebookLmExport(List<NotebookExportItem> items) {
  if (items.isEmpty) return '';
  final buffer = StringBuffer();
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    if (i > 0) buffer.writeln();
    buffer.writeln('${i + 1}. ${item.title}');
    if (item.url.isNotEmpty) {
      buffer.writeln(item.url);
    }
  }
  return buffer.toString().trimRight();
}

class NotebookLmScreen extends StatefulWidget {
  const NotebookLmScreen({super.key});

  static String? validateManualLinkUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return '영상 주소를 입력해 주세요.';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.trim().isEmpty) {
      return 'http:// 또는 https://로 시작하는 올바른 주소를 입력해 주세요.';
    }
    return null;
  }


  @override
  State<NotebookLmScreen> createState() => _NotebookLmScreenState();
}

class _NotebookLmScreenState extends State<NotebookLmScreen> {
  static const int _notebookMaxBytes = 200 * 1024 * 1024;
  final Set<String> _selectedIds = <String>{};
  final List<NotebookExportItem> _customItems = <NotebookExportItem>[];
  List<Map<Object?, Object?>> _savedFiles = const [];
  bool _loadedSaved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedSaved) {
      _loadedSaved = true;
      unawaited(_loadSavedFiles());
    }
  }

  Future<void> _loadSavedFiles() async {
    final state = AppStateScope.of(context);
    if (state.capabilities.sdkInt < 29) return;
    try {
      final rows = await state.nativeBridge.listRecordings();
      if (!mounted) return;
      setState(() => _savedFiles = rows ?? const []);
    } catch (_) {
      // Non-Android / unavailable.
    }
  }

  Future<void> _sendSavedFile(Map<Object?, Object?> row) async {
    final rawUri = row['uri']?.toString() ?? '';
    final uri = Uri.tryParse(rawUri);
    if (uri == null || uri.scheme != 'content') return;
    final name = row['name']?.toString() ?? '저장 파일';
    // 5.26.184 (L5): same confirmation as the library file menu.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('NotebookLM으로 보내기'),
        content: Text('$name 파일을 NotebookLM으로 보낼까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('취소'),
          ),
          TextButton(
            key: const ValueKey('notebook-send-confirm'),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('보내기'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await phonePage(
      context,
      'notebookSaved',
      uri: uri,
      title: name,
    );
  }

  List<NotebookExportItem> _collectItems(AppState state) {
    final seen = <String>{};
    final items = <NotebookExportItem>[];

    void add(NotebookExportItem item) {
      final key = item.url.isNotEmpty ? item.url : item.id;
      if (key.isEmpty || !seen.add(key)) return;
      items.add(item);
    }

    for (final item in _customItems) {
      add(item);
    }
    final current = state.playback.currentVideo;
    if (current != null && !state.playback.isLive && current.url.isNotEmpty) {
      add(
        NotebookExportItem(
          id: 'current:${current.url}',
          title: current.title,
          url: current.url,
          subtitle: current.date.isNotEmpty ? '현재 재생 · ${current.date}' : '현재 재생',
        ),
      );
    }
    for (final resume in state.sortedResumeList) {
      add(
        NotebookExportItem(
          id: 'resume:${resume.key}',
          title: resume.title,
          url: resume.url,
          subtitle: resume.date.isNotEmpty ? '이어보기 · ${resume.date}' : '이어보기',
        ),
      );
    }
    for (final playlist in state.userPlaylists) {
      for (final video in playlist.videos) {
        add(
          NotebookExportItem(
            id: 'pl:${playlist.id}:${video.url}',
            title: video.title,
            url: video.url,
            subtitle: video.date.isNotEmpty
                ? '${playlist.name} · ${video.date}'
                : playlist.name,
          ),
        );
      }
    }
    return items;
  }

  Future<void> _copyAndNotify(
    List<NotebookExportItem> selected, {
    bool openNotebookLm = false,
  }) async {
    if (selected.isEmpty) return;
    final formatted = formatNotebookLmExport(selected);
    await Clipboard.setData(ClipboardData(text: formatted));
    if (!mounted) return;
    if (openNotebookLm) {
      final uri = Uri.parse('https://notebooklm.google.com/');
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              launched
                  ? '${selected.length}개 항목을 복사하고 NotebookLM을 열었어요.'
                  : '${selected.length}개 항목을 복사했어요. 브라우저에서 NotebookLM에 붙여넣어 주세요.',
            ),
          ),
        );
      return;
    }
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text('${selected.length}개 제목·주소를 복사했어요.')),
      );
  }

  Future<void> _addManualLink() async {
    final added = await showDialog<NotebookExportItem>(
      context: context,
      builder: (_) => const _ManualLinkDialog(),
    );
    if (added == null || !mounted) return;
    setState(() {
      _customItems.insert(0, added);
      _selectedIds.add(added.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    final items = _collectItems(state);
    final selected =
        items.where((item) => _selectedIds.contains(item.id)).toList(growable: false);
    final allSelected = items.isNotEmpty && selected.length == items.length;

    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: 'NotebookLM으로 보내기',
            onBack: () => Navigator.of(context).maybePop(),
            trailing: TextButton.icon(
              onPressed: _addManualLink,
              icon: const Icon(Icons.add_link_rounded, size: 18),
              label: const Text('링크 추가'),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '보낼 말씀을 여러 개 선택하세요',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: c.ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '선택한 말씀의 제목과 주소를 한 번에 복사하거나 NotebookLM을 바로 열어 붙여넣을 수 있어요.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.45,
                                  color: c.secondary,
                                ),
                              ),
                              if (items.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        setState(() {
                                          if (allSelected) {
                                            _selectedIds.clear();
                                          } else {
                                            _selectedIds
                                              ..clear()
                                              ..addAll(items.map((e) => e.id));
                                          }
                                        });
                                      },
                                      icon: Icon(
                                        allSelected
                                            ? Icons.deselect_rounded
                                            : Icons.select_all_rounded,
                                        size: 18,
                                      ),
                                      label: Text(allSelected ? '선택 해제' : '전체 선택'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 48),
                                        tapTargetSize: MaterialTapTargetSize.padded,
                                      ),
                                    ),
                                    Text(
                                      '${selected.length} / ${items.length} 선택됨',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: c.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (items.isEmpty)
                          SanctuaryCard(
                            child: Text(
                              '최근 재생한 말씀이나 재생목록이 아직 없어요. 말씀을 재생하거나 오른쪽 위 ‘링크 추가’로 주소를 넣어 보세요.',
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.5,
                                color: c.secondary,
                              ),
                            ),
                          )
                        else
                          SanctuaryCard(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                for (var i = 0; i < items.length; i++) ...[
                                  CheckboxListTile(
                                    value: _selectedIds.contains(items[i].id),
                                    onChanged: (checked) {
                                      setState(() {
                                        if (checked == true) {
                                          _selectedIds.add(items[i].id);
                                        } else {
                                          _selectedIds.remove(items[i].id);
                                        }
                                      });
                                    },
                                    title: Text(
                                      items[i].title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: c.ink,
                                      ),
                                    ),
                                    subtitle: items[i].subtitle.isNotEmpty
                                        ? Text(
                                            items[i].subtitle,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: c.secondary,
                                            ),
                                          )
                                        : null,
                                  ),
                                  if (i < items.length - 1)
                                    Divider(
                                      height: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: c.separator,
                                    ),
                                ],
                              ],
                            ),
                          ),
                        if (_savedFiles.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          SanctuarySectionHeader(
                            title: '저장된 파일 바로 보내기 (${_savedFiles.length})',
                            compact: true,
                          ),
                          SanctuaryCard(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                for (var i = 0; i < _savedFiles.length; i++) ...[
                                  Builder(
                                    builder: (context) {
                                      final row = _savedFiles[i];
                                      final name = row['name']?.toString() ?? '저장 파일';
                                      final bytes = (row['bytes'] as num?)?.toInt() ?? 0;
                                      final mb = (bytes / 1048576).toStringAsFixed(1);
                                      final overLimit = bytes > _notebookMaxBytes;
                                      final isVideo = row['kind'] == 'video';
                                      return ListTile(
                                        leading: Icon(
                                          isVideo ? Icons.videocam_outlined : Icons.headphones_outlined,
                                          color: c.accent,
                                        ),
                                        title: Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: c.ink,
                                          ),
                                        ),
                                        subtitle: Text(
                                          overLimit
                                              ? '$mb MB · 200MB 초과 (음성 추출·분할 전송 안내)'
                                              : isVideo
                                                  ? '$mb MB · 음성 추출 후 NotebookLM 전송'
                                                  : '$mb MB · 바로 전송 가능',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: overLimit ? c.accent : c.secondary,
                                          ),
                                        ),
                                        trailing: OutlinedButton(
                                          onPressed: () => _sendSavedFile(row),
                                          child: const Text('보내기'),
                                        ),
                                      );
                                    },
                                  ),
                                  if (i < _savedFiles.length - 1)
                                    Divider(
                                      height: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: c.separator,
                                    ),
                                ],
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
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: c.surface,
                border: Border(top: BorderSide(color: c.separator)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: selected.isEmpty
                              ? null
                              : () => _copyAndNotify(selected),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text('제목·주소 복사'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            tapTargetSize: MaterialTapTargetSize.padded,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: selected.isEmpty
                              ? null
                              : () => _copyAndNotify(
                                    selected,
                                    openNotebookLm: true,
                                  ),
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: const Text('NotebookLM 열기'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            tapTargetSize: MaterialTapTargetSize.padded,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}

class _ManualLinkDialog extends StatefulWidget {
  const _ManualLinkDialog();

  @override
  State<_ManualLinkDialog> createState() => _ManualLinkDialogState();
}

class _ManualLinkDialogState extends State<_ManualLinkDialog> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  String? _urlError;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final err = NotebookLmScreen.validateManualLinkUrl(_urlCtrl.text);
    if (err != null) {
      setState(() => _urlError = err);
      return;
    }
    final url = _urlCtrl.text.trim();
    final title = _titleCtrl.text.trim().isEmpty
        ? '직접 추가한 영상'
        : _titleCtrl.text.trim();
    Navigator.pop(
      context,
      NotebookExportItem(
        id: 'custom:${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        url: url,
        subtitle: '직접 추가',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('직접 링크 추가'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(textInputAction: TextInputAction.done, 
              key: const ValueKey('notebook-manual-title'),
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: '제목',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(textInputAction: TextInputAction.done, 
              key: const ValueKey('notebook-manual-url'),
              controller: _urlCtrl,
              keyboardType: TextInputType.url,
              onChanged: (_) {
                if (_urlError != null) {
                  setState(() => _urlError = null);
                }
              },
              decoration: InputDecoration(
                labelText: '영상 주소 (https://...)',
                border: const OutlineInputBorder(),
                errorText: _urlError,
                errorMaxLines: 2,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: const Text('취소'),
        ),
        FilledButton(
          key: const ValueKey('notebook-manual-submit'),
          onPressed: _submit,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: const Text('추가'),
        ),
      ],
    );
  }
}
