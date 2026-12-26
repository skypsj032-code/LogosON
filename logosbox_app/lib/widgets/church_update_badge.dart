import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/church_update_alerts.dart';
import '../theme/logos_tokens.dart';

/// 5.26.202: small `N` dot shown next to `교우소식` / `교회 주보` while a new
/// post has not been opened yet.
class ChurchUpdateBadge extends StatelessWidget {
  const ChurchUpdateBadge({super.key, required this.kind});

  final ChurchUpdateKind kind;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.maybeOf(context);
    if (state == null || !state.updates.unread(kind)) {
      return const SizedBox.shrink();
    }
    return Semantics(
      label: '${kind.label} 새 글',
      child: Container(
        key: ValueKey('church-update-badge-${kind.key}'),
        margin: const EdgeInsets.only(left: 6),
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Color(0xFFE53935),
          shape: BoxShape.circle,
        ),
        child: const Text(
          'N',
          style: TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w900,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// Menu trailing: optional `N` badge followed by the usual chevron.
class ChurchUpdateMenuTrailing extends StatelessWidget {
  const ChurchUpdateMenuTrailing({super.key, required this.kind});

  final ChurchUpdateKind kind;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ChurchUpdateBadge(kind: kind),
        const SizedBox(width: 4),
        Icon(Icons.chevron_right_rounded, size: 21, color: context.logos.tertiary),
      ],
    );
  }
}
