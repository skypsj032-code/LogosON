import 'package:material_ui/material_ui.dart';

import '../theme/logos_tokens.dart';

/// 5.26.195: rounded pill search field with a burgundy focus border, a clear
/// (X) button while non-empty, and a burgundy pill "검색" button.
class ModernSearchBar extends StatefulWidget {
  const ModernSearchBar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onSubmit,
    this.onChanged,
    this.onClear,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String hintText;
  final VoidCallback onSubmit;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;
  final bool enabled;

  @override
  State<ModernSearchBar> createState() => _ModernSearchBarState();
}

class _ModernSearchBarState extends State<ModernSearchBar> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
    widget.controller.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant ModernSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    _focus.removeListener(_refresh);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final focused = _focus.hasFocus;
    final hasText = widget.controller.text.isNotEmpty;
    final field = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: focused ? c.primaryFill : c.cardBorder,
          width: focused ? 1.5 : 1,
        ),
        boxShadow: focused
            ? [
                BoxShadow(
                  color: c.primaryFill.withValues(alpha: 0.14),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          Icon(
            Icons.search_rounded,
            size: 21,
            color: focused ? c.primaryFill : c.tertiary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => widget.onSubmit(),
              onChanged: widget.onChanged,
              style: TextStyle(
                fontSize: 16,
                height: 1.4,
                letterSpacing: 0,
                color: c.ink,
              ),
              decoration: InputDecoration(
                hintText: widget.hintText,
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 9),
                hintStyle: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  letterSpacing: 0,
                  color: c.secondary,
                ),
              ),
            ),
          ),
          if (hasText)
            IconButton(
              key: const ValueKey('search-clear'),
              tooltip: '검색어 지우기',
              onPressed: () {
                widget.controller.clear();
                widget.onClear?.call();
                widget.onChanged?.call('');
              },
              icon: Icon(Icons.close_rounded, size: 19, color: c.tertiary),
            )
          else
            const SizedBox(width: 12),
        ],
      ),
    );
    final submit = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: LogosButton.height),
      child: FilledButton(
        onPressed: widget.enabled ? widget.onSubmit : null,
        style: FilledButton.styleFrom(
          backgroundColor: c.primaryFill,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LogosButton.radius),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
        ),
        child: const Text('검색'),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Keep enough room for Korean input even with the clear button visible.
        final em = MediaQuery.textScalerOf(context).scale(15);
        if (constraints.maxWidth < 132 + 11 * em) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [field, const SizedBox(height: 8), submit],
          );
        }
        return Row(
          children: [
            Expanded(child: field),
            const SizedBox(width: 8),
            submit,
          ],
        );
      },
    );
  }
}
