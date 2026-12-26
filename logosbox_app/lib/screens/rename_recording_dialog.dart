import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';

String sanitizeRecordingName(String raw) {
  return raw.trim().replaceAll(RegExp(r'[/\\:*?"<>|]'), '_').trim();
}

Future<bool> showRenameRecordingDialog(
  BuildContext context, {
  required String uri,
  required String currentName,
}) async {
  final dot = currentName.lastIndexOf('.');
  final initialBase =
      dot > 0 && dot < currentName.length - 1 ? currentName.substring(0, dot) : currentName;

  final nextName = await showDialog<String>(
    context: context,
    builder: (_) => _RenameRecordingDialog(initialBase: initialBase),
  );

  if (nextName == null || nextName.isEmpty || !context.mounted) return false;
  final state = AppStateScope.of(context);
  final ok = await state.nativeBridge.renameRecording(uri, nextName);
  if (!context.mounted) return ok;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(ok ? '파일 이름을 변경했어요.' : '파일 이름을 변경하지 못했어요.'),
      ),
    );
  return ok;
}

class _RenameRecordingDialog extends StatefulWidget {
  const _RenameRecordingDialog({required this.initialBase});

  final String initialBase;

  @override
  State<_RenameRecordingDialog> createState() => _RenameRecordingDialogState();
}

class _RenameRecordingDialogState extends State<_RenameRecordingDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialBase);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final cleaned = sanitizeRecordingName(_controller.text);
    if (cleaned.isNotEmpty) Navigator.pop(context, cleaned);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('파일 이름 변경'),
      content: TextField(textInputAction: TextInputAction.done, 
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        decoration: const InputDecoration(
          hintText: '새 파일 이름 입력',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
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
          onPressed: _submit,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: const Text('저장'),
        ),
      ],
    );
  }
}
