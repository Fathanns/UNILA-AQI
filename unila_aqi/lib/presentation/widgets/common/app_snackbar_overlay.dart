import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

class _OverlaySnackBarData {
  final String message;
  final Color backgroundColor;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _OverlaySnackBarData({
    required this.message,
    required this.backgroundColor,
    required this.duration,
    this.actionLabel,
    this.onAction,
  });
}

/// Overlay global untuk menampilkan SnackBar di atas [Navigator],
/// sehingga tidak pernah tertutup oleh [Drawer], scrim, atau bottom sheet.
class AppSnackBarOverlay extends StatefulWidget {
  final Widget child;

  const AppSnackBarOverlay({
    super.key,
    required this.child,
  });

  static _AppSnackBarOverlayState? _activeState;

  /// Menampilkan SnackBar di lapisan overlay teratas.
  /// Mengembalikan `true` jika overlay terpasang dan berhasil ditampilkan.
  static bool show({
    required String message,
    required Color backgroundColor,
    Duration duration = const Duration(milliseconds: 2500),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final state = _activeState;
    if (state == null || !state.mounted) {
      return false;
    }
    state._show(
      _OverlaySnackBarData(
        message: message,
        backgroundColor: backgroundColor,
        duration: duration,
        actionLabel: actionLabel,
        onAction: onAction,
      ),
    );
    return true;
  }

  /// Menyembunyikan SnackBar yang sedang aktif di lapisan overlay.
  static void hide({bool immediate = false}) {
    final state = _activeState;
    if (state == null || !state.mounted) return;
    state._dismiss(immediate: immediate);
  }

  @override
  State<AppSnackBarOverlay> createState() => _AppSnackBarOverlayState();
}

class _AppSnackBarOverlayState extends State<AppSnackBarOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  Timer? _hideTimer;
  _OverlaySnackBarData? _current;
  int _entryId = 0;

  @override
  void initState() {
    super.initState();
    AppSnackBarOverlay._activeState = this;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 180),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller.dispose();
    if (identical(AppSnackBarOverlay._activeState, this)) {
      AppSnackBarOverlay._activeState = null;
    }
    super.dispose();
  }

  void _show(_OverlaySnackBarData data) {
    _hideTimer?.cancel();
    final nextId = ++_entryId;
    setState(() {
      _current = data;
    });
    _controller.forward(from: 0.0);
    _hideTimer = Timer(data.duration, () {
      _dismiss(expectedId: nextId);
    });
  }

  void _dismiss({int? expectedId, bool immediate = false}) {
    if (expectedId != null && expectedId != _entryId) return;
    _hideTimer?.cancel();
    if (_current == null) return;

    if (immediate) {
      if (mounted) {
        setState(() {
          _current = null;
        });
      }
      return;
    }

    final dismissId = _entryId;
    _controller.reverse().then((_) {
      if (!mounted) return;
      if (dismissId == _entryId) {
        setState(() {
          _current = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final bottomInset =
        math.max(mediaQuery.viewInsets.bottom, mediaQuery.padding.bottom) + 16.0;
    final current = _current;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (current != null)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            left: 16,
            right: 16,
            bottom: bottomInset,
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: SlideTransition(
                position: _slideAnimation,
                child: Dismissible(
                  key: ValueKey<int>(_entryId),
                  direction: DismissDirection.down,
                  onDismissed: (_) => _dismiss(immediate: true),
                  child: Semantics(
                    liveRegion: true,
                    container: true,
                    child: Material(
                      color: current.backgroundColor,
                      elevation: 6,
                      borderRadius: BorderRadius.circular(8),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                current.message,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                  height: 1.35,
                                ),
                              ),
                            ),
                            if (current.actionLabel != null &&
                                current.onAction != null) ...[
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: () {
                                  final callback = current.onAction;
                                  _dismiss(immediate: true);
                                  callback?.call();
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  minimumSize: const Size(48, 36),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  current.actionLabel!,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
