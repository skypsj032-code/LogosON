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
  final controller = TextEditingController(text: initialBase);

  final nextName = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('파일 이름 변경'),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 80,
        decoration: const InputDecoration(
          hintText: '새 파일 이름 입력',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (value) {
          final cleaned = sanitizeRecordingName(value);
          if (cleaned.isNotEmpty) Navigator.pop(dialog, cleaned);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            final cleaned = sanitizeRecordingName(controller.text);
            if (cleaned.isNotEmpty) Navigator.pop(dialog, cleaned);
          },
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: const Text('저장'),
        ),
      ],
    ),
  );
  controller.dispose();

  if (nextName == null || nextName.isEmpty || !context.mounted) return false;
  final state = AppStateScope.of(context);
  final ok = await state.nativeBridge.renameRecording(uri, nextName);
  if (!context.mounted) return ok;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(ok ? '파일 이름을 변경했어요.' : '파일 이름을 변경하지 못했어요.'),
      ),
    );
  return ok;
}
