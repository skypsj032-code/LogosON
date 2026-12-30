import 'logos_motion.dart';
import 'package:material_ui/material_ui.dart';

/// 5.26.184 (UX audit M1–M4): ask before deleting user data.
/// Returns true only when the user taps [confirmLabel].
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '삭제',
  Key? confirmKey,
}) async {
  final ok = await showOriginAwareDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('취소'),
        ),
        FilledButton(
          key: confirmKey,
          onPressed: () => Navigator.pop(dialog, true),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok == true;
}
