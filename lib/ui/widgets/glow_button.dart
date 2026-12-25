import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

class GlowButton extends StatefulWidget {
  const GlowButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = AppColors.p1,
    this.textColor = AppColors.bgDeep,
    this.height = 56,
    this.outlined = false,
    this.expanded = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final Color textColor;
  final double height;
  final bool outlined;
  final bool expanded;

  @override
  State<GlowButton> createState() => _GlowButtonState();
}

class _GlowButtonState extends State<GlowButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final effectiveColor = enabled ? widget.color : AppColors.textMuted;

    final content = AnimatedScale(
      scale: _pressed && enabled ? 0.96 : 1.0,
      duration: const Duration(milliseconds: 90),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: widget.height,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: widget.outlined ? effectiveColor.withValues(alpha: 0.12) : effectiveColor,
          border: Border.all(
            color: widget.outlined ? effectiveColor : Colors.white.withValues(alpha: 0.18),
            width: widget.outlined ? 1.6 : 1,
          ),
          boxShadow: enabled && !widget.outlined
              ? [
                  BoxShadow(
                    color: effectiveColor.withValues(alpha: _pressed ? 0.2 : 0.38),
                    blurRadius: _pressed ? 8 : 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : const [],
        ),
        child: Row(
          mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.icon != null) ...[
              Icon(
                widget.icon,
                color: widget.outlined ? effectiveColor : widget.textColor,
                size: 22,
              ),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                widget.label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.outlined ? effectiveColor : widget.textColor,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled
          ? (_) {
              setState(() => _pressed = false);
              widget.onPressed?.call();
            }
          : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      child: widget.expanded ? SizedBox(width: double.infinity, child: content) : content,
    );
  }
}
