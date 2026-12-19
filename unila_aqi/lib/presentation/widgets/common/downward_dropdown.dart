import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';

/// Dropdown trigger and overlay menu that always opens strictly downward below
/// the trigger box and scrolls vertically when items exceed the menu height.
class DownwardDropdown<T> extends StatefulWidget {
  final T? value;
  final List<T> items;
  final ValueChanged<T>? onChanged;
  final String? hint;
  final String Function(T item)? labelBuilder;
  final Widget? leadingIcon;
  final Color backgroundColor;
  final Color borderColor;
  final double borderRadius;
  final double maxMenuHeight;
  final double itemHeight;
  final EdgeInsetsGeometry padding;
  final double menuGap;

  const DownwardDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.labelBuilder,
    this.leadingIcon,
    this.backgroundColor = Colors.white,
    this.borderColor = AppColors.border,
    this.borderRadius = 8,
    this.maxMenuHeight = 280,
    this.itemHeight = 48,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.menuGap = 4,
  });

  @override
  State<DownwardDropdown<T>> createState() => _DownwardDropdownState<T>();
}

class _DownwardDropdownState<T> extends State<DownwardDropdown<T>> {
  bool _isOpen = false;

  String _labelFor(T item) =>
      widget.labelBuilder?.call(item) ?? item.toString();

  TextStyle _resolvedTextStyle(BuildContext context, {required Color color}) {
    return Theme.of(context).textTheme.titleMedium?.copyWith(color: color) ??
        TextStyle(fontSize: 16, color: color);
  }

  Future<void> _openMenu() async {
    if (_isOpen || widget.onChanged == null || widget.items.isEmpty) return;

    FocusScope.of(context).unfocus();

    final renderObject = context.findRenderObject();
    final navigator = Navigator.of(context);
    final overlayRenderObject = navigator.overlay?.context.findRenderObject();
    if (renderObject is! RenderBox ||
        overlayRenderObject is! RenderBox ||
        !renderObject.hasSize ||
        !overlayRenderObject.hasSize) {
      return;
    }

    final buttonOffset = renderObject.localToGlobal(
      Offset.zero,
      ancestor: overlayRenderObject,
    );
    final buttonRect = buttonOffset & renderObject.size;
    final barrierLabel = MaterialLocalizations.of(
      context,
    ).modalBarrierDismissLabel;
    final baseTextStyle = _resolvedTextStyle(
      context,
      color: AppColors.textPrimary,
    );

    setState(() => _isOpen = true);
    _DropdownSelection<T>? result;
    try {
      result = await navigator.push<_DropdownSelection<T>>(
        _DownwardDropdownRoute<T>(
          buttonRect: buttonRect,
          items: List<T>.unmodifiable(widget.items),
          selectedValue: widget.value,
          labelBuilder: _labelFor,
          leadingIcon: widget.leadingIcon,
          borderRadius: widget.borderRadius,
          maxMenuHeight: widget.maxMenuHeight,
          itemHeight: widget.itemHeight,
          menuGap: widget.menuGap,
          baseTextStyle: baseTextStyle,
          barrierLabel: barrierLabel,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isOpen = false);
      }
    }

    if (!mounted) return;
    final currentOnChanged = widget.onChanged;
    if (result != null &&
        result.value != widget.value &&
        currentOnChanged != null) {
      currentOnChanged(result.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    final selectedValue = widget.value;
    final hasValue =
        selectedValue != null && widget.items.contains(selectedValue);
    final displayText = hasValue
        ? _labelFor(selectedValue)
        : (widget.hint ?? '');
    final leadingIcon = widget.leadingIcon;
    final isEnabled = widget.onChanged != null && widget.items.isNotEmpty;
    final textColor = hasValue && isEnabled
        ? AppColors.textPrimary
        : AppColors.textHint;

    return Semantics(
      button: true,
      enabled: isEnabled,
      expanded: _isOpen,
      label: displayText,
      child: Material(
        color: widget.backgroundColor,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: _isOpen ? AppColors.primary : widget.borderColor,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: isEnabled ? _openMenu : null,
          child: ConstrainedBox(
            // Match bordered DropdownButton total height (48 dp + 2 dp border).
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension + 2,
            ),
            child: Padding(
              padding: widget.padding,
              child: Row(
                children: [
                  if (leadingIcon != null) ...[
                    leadingIcon,
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      displayText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _resolvedTextStyle(context, color: textColor),
                    ),
                  ),
                  Icon(
                    _isOpen ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                    color: isEnabled ? Colors.grey.shade700 : Colors.grey,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DropdownSelection<T> {
  final T value;

  const _DropdownSelection(this.value);
}

class _DownwardDropdownRoute<T> extends PopupRoute<_DropdownSelection<T>> {
  final Rect buttonRect;
  final List<T> items;
  final T? selectedValue;
  final String Function(T item) labelBuilder;
  final Widget? leadingIcon;
  final double borderRadius;
  final double maxMenuHeight;
  final double itemHeight;
  final double menuGap;
  final TextStyle baseTextStyle;
  final String _barrierLabel;

  _DownwardDropdownRoute({
    required this.buttonRect,
    required this.items,
    required this.selectedValue,
    required this.labelBuilder,
    required this.leadingIcon,
    required this.borderRadius,
    required this.maxMenuHeight,
    required this.itemHeight,
    required this.menuGap,
    required this.baseTextStyle,
    required String barrierLabel,
  }) : _barrierLabel = barrierLabel;

  @override
  Color get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => _barrierLabel;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 140);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 100);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final mediaQuery = MediaQuery.of(context);
    final opacityAnimation = animation.drive(
      CurveTween(curve: Curves.easeOutCubic),
    );
    final scaleAnimation = animation.drive(
      Tween<double>(
        begin: 0.96,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        const double horizontalMargin = 8.0;
        final double overlayWidth = constraints.maxWidth;
        final double overlayHeight = constraints.maxHeight;
        final double maxAllowedWidth = math.max(
          0.0,
          overlayWidth - horizontalMargin * 2,
        );
        final double menuWidth = buttonRect.width.clamp(0.0, maxAllowedWidth);
        final double left = buttonRect.left.clamp(
          horizontalMargin,
          math.max(
            horizontalMargin,
            overlayWidth - menuWidth - horizontalMargin,
          ),
        );
        final double top = buttonRect.bottom + menuGap;
        final double navSafe = mediaQuery.padding.bottom + 16.0;
        final double availableWithKeyboard =
            overlayHeight - top - (navSafe + mediaQuery.viewInsets.bottom);
        final double availableWithoutKeyboard = math.max(
          0.0,
          overlayHeight - top - navSafe,
        );
        // Avoid squishing the menu to a sliver while a dismissed keyboard closes.
        final double clampedBelow = availableWithKeyboard >= itemHeight
            ? availableWithKeyboard
            : (mediaQuery.viewInsets.bottom > 0
                  ? availableWithoutKeyboard
                  : math.max(0.0, availableWithKeyboard));
        final double effectiveMaxHeight = math.min(maxMenuHeight, clampedBelow);

        if (menuWidth <= 0 || effectiveMaxHeight <= 0) {
          return const SizedBox.shrink();
        }

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: menuWidth,
              child: FadeTransition(
                opacity: opacityAnimation,
                child: ScaleTransition(
                  alignment: Alignment.topCenter,
                  scale: scaleAnimation,
                  child: _DownwardMenuSurface<T>(
                    items: items,
                    selectedValue: selectedValue,
                    labelBuilder: labelBuilder,
                    leadingIcon: leadingIcon,
                    borderRadius: borderRadius,
                    maxHeight: effectiveMaxHeight,
                    itemHeight: itemHeight,
                    baseTextStyle: baseTextStyle,
                    onSelected: (item) {
                      Navigator.of(context).pop(_DropdownSelection<T>(item));
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DownwardMenuSurface<T> extends StatefulWidget {
  final List<T> items;
  final T? selectedValue;
  final String Function(T item) labelBuilder;
  final Widget? leadingIcon;
  final double borderRadius;
  final double maxHeight;
  final double itemHeight;
  final TextStyle baseTextStyle;
  final ValueChanged<T> onSelected;

  const _DownwardMenuSurface({
    required this.items,
    required this.selectedValue,
    required this.labelBuilder,
    required this.leadingIcon,
    required this.borderRadius,
    required this.maxHeight,
    required this.itemHeight,
    required this.baseTextStyle,
    required this.onSelected,
  });

  @override
  State<_DownwardMenuSurface<T>> createState() =>
      _DownwardMenuSurfaceState<T>();
}

class _DownwardMenuSurfaceState<T> extends State<_DownwardMenuSurface<T>> {
  static const double _verticalPadding = 4.0;
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    final selectedValue = widget.selectedValue;
    final selectedIndex = selectedValue != null
        ? widget.items.indexOf(selectedValue)
        : -1;
    final viewportHeight = math.max(
      0.0,
      widget.maxHeight - _verticalPadding * 2,
    );
    final maxScroll = math.max(
      0.0,
      widget.items.length * widget.itemHeight - viewportHeight,
    );
    final initialOffset = selectedIndex > 0 && maxScroll > 0
        ? (selectedIndex * widget.itemHeight -
                  (viewportHeight - widget.itemHeight) / 2)
              .clamp(0.0, maxScroll)
        : 0.0;
    _scrollController = ScrollController(initialScrollOffset: initialOffset);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contentHeight =
        widget.items.length * widget.itemHeight + _verticalPadding * 2;
    final needsScroll = contentHeight > widget.maxHeight + 0.5;
    final double resolvedHeight = math.min(contentHeight, widget.maxHeight);
    final leadingIcon = widget.leadingIcon;
    final selectedValue = widget.selectedValue;

    return Material(
      elevation: 6,
      color: Colors.white,
      shadowColor: Colors.black26,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        side: const BorderSide(color: AppColors.border),
      ),
      child: SizedBox(
        height: resolvedHeight,
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          removeBottom: true,
          child: Scrollbar(
            controller: _scrollController,
            thumbVisibility: needsScroll,
            radius: const Radius.circular(4),
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(vertical: _verticalPadding),
              physics: needsScroll
                  ? const ClampingScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              itemExtent: widget.itemHeight,
              itemCount: widget.items.length,
              itemBuilder: (context, index) {
                final item = widget.items[index];
                final isSelected =
                    selectedValue != null && item == selectedValue;
                final label = widget.labelBuilder(item);

                return Semantics(
                  button: true,
                  selected: isSelected,
                  label: label,
                  child: Ink(
                    color: isSelected
                        ? AppColors.primary.withValues(alpha: 0.08)
                        : Colors.transparent,
                    child: InkWell(
                      onTap: () => widget.onSelected(item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            if (leadingIcon != null) ...[
                              leadingIcon,
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: widget.baseTextStyle.copyWith(
                                  color: isSelected
                                      ? AppColors.primary
                                      : AppColors.textPrimary,
                                  fontWeight: isSelected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                            if (isSelected) ...[
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: AppColors.primary,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}