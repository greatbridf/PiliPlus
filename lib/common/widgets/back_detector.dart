import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter/gestures.dart'
    show
        PointerDownEvent,
        PointerEvent,
        PointerPanZoomEndEvent,
        PointerPanZoomStartEvent,
        PointerPanZoomUpdateEvent,
        kBackMouseButton;
import 'package:flutter/rendering.dart' show HitTestEntry, RenderProxySliver;
import 'package:material_ui/material_ui.dart';

class BackDetector extends StatelessWidget {
  const BackDetector({
    super.key,
    required this.onBack,
    required this.child,
  });

  final Widget child;

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: .translucent,
      onPointerDown: _onPointerDown,
      child: child,
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.buttons == kBackMouseButton) {
      onBack();
    }
  }
}

class _TrackpadBackHandler {
  static const double _kLockSlop = 12.0;
  static const double _kTriggerDistance = 72.0;
  static const double _kEndTriggerDistance = 36.0;
  static const double _kAngleRatio = 2.0;
  static const double _kReverseCancelThreshold = 20.0;
  static const double _kEndReverseTolerance = 8.0;
  static const Duration _kCooldown = Duration(milliseconds: 250);

  static DateTime? _lastBackTime;

  int? _activePointer;
  bool _eligible = false;
  bool _lockedHorizontal = false;
  bool _rejected = false;
  bool _triggered = false;
  bool _horizontalScrolled = false;
  double _peakDx = 0.0;
  Offset _lastPan = .zero;

  static bool canPopRoute(ModalRoute<dynamic>? route) {
    return route != null && route.isCurrent && !route.isFirst;
  }

  void handlePanZoomStart(
    PointerPanZoomStartEvent event, {
    required bool canTrigger,
  }) {
    _activePointer = event.pointer;
    _eligible = canTrigger;
    _lockedHorizontal = false;
    _rejected = false;
    _triggered = false;
    _horizontalScrolled = false;
    _peakDx = 0.0;
    _lastPan = .zero;
  }

  void handlePanZoomUpdate(
    PointerPanZoomUpdateEvent event,
    VoidCallback onBack,
  ) {
    if (event.pointer != _activePointer ||
        !_eligible ||
        _triggered ||
        _rejected ||
        _horizontalScrolled) {
      return;
    }

    if ((event.scale - 1.0).abs() > 0.05 || event.rotation.abs() > 0.05) {
      _rejected = true;
      return;
    }

    final pan = event.pan;
    _lastPan = pan;
    final dx = pan.dx;
    final absDy = pan.dy.abs();

    if (!_lockedHorizontal) {
      if (dx < -4.0) {
        _rejected = true;
        return;
      }
      if (absDy > 8.0 && dx.abs() <= absDy * _kAngleRatio) {
        _rejected = true;
        return;
      }
      if (dx >= _kLockSlop && dx > absDy * _kAngleRatio) {
        _lockedHorizontal = true;
      } else {
        return;
      }
    }

    if (dx > _peakDx) {
      _peakDx = dx;
    }

    if (dx < _peakDx - _kReverseCancelThreshold || dx <= absDy * _kAngleRatio) {
      _rejected = true;
      return;
    }

    if (dx >= _kTriggerDistance) {
      _fire(onBack);
    }
  }

  void handlePanZoomEnd(
    PointerPanZoomEndEvent event,
    VoidCallback onBack,
  ) {
    if (event.pointer != _activePointer) {
      return;
    }
    if (_eligible &&
        !_triggered &&
        !_rejected &&
        !_horizontalScrolled &&
        _lockedHorizontal) {
      final dx = _lastPan.dx;
      final absDy = _lastPan.dy.abs();
      if (dx >= _kEndTriggerDistance &&
          dx >= _peakDx - _kEndReverseTolerance &&
          dx > absDy * _kAngleRatio) {
        _fire(onBack);
      }
    }
    _activePointer = null;
    _eligible = false;
  }

  bool handleScrollNotification(ScrollNotification notification) {
    if (_activePointer == null || !_eligible || _triggered || _rejected) {
      return false;
    }
    if (notification is ScrollUpdateNotification &&
        notification.metrics.axis == Axis.horizontal) {
      final delta = notification.scrollDelta;
      if (delta != null && delta != 0.0) {
        final metrics = notification.metrics;
        final prevPixels = metrics.pixels - delta;
        if ((delta < 0 && prevPixels > metrics.minScrollExtent + 0.5) ||
            (delta > 0 && prevPixels < metrics.maxScrollExtent - 0.5)) {
          _horizontalScrolled = true;
        }
      }
    }
    return false;
  }

  void _fire(VoidCallback onBack) {
    final now = DateTime.now();
    if (_lastBackTime != null && now.difference(_lastBackTime!) < _kCooldown) {
      return;
    }
    _lastBackTime = now;
    _triggered = true;
    onBack();
  }
}

class TrackpadBackDetector extends StatefulWidget {
  const TrackpadBackDetector({
    super.key,
    required this.child,
    this.canTrigger,
    this.onBack,
  });

  final Widget child;
  final ValueGetter<bool>? canTrigger;
  final VoidCallback? onBack;

  @override
  State<TrackpadBackDetector> createState() => _TrackpadBackDetectorState();
}

class _TrackpadBackDetectorState extends State<TrackpadBackDetector> {
  final _TrackpadBackHandler _handler = _TrackpadBackHandler();
  ModalRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PlatformUtils.isDesktop) {
      _route = ModalRoute.of(context);
    }
  }

  void _triggerBack() {
    if (!mounted || !_TrackpadBackHandler.canPopRoute(_route)) {
      return;
    }
    if (widget.onBack case final onBack?) {
      onBack();
    } else {
      Navigator.maybePop(context);
    }
  }

  void _onPanZoomStart(PointerPanZoomStartEvent event) {
    final eligible =
        _TrackpadBackHandler.canPopRoute(_route) &&
        (widget.canTrigger?.call() ?? true);
    _handler.handlePanZoomStart(event, canTrigger: eligible);
  }

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    _handler.handlePanZoomUpdate(event, _triggerBack);
  }

  void _onPanZoomEnd(PointerPanZoomEndEvent event) {
    _handler.handlePanZoomEnd(event, _triggerBack);
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformUtils.isDesktop) {
      return widget.child;
    }
    return NotificationListener<ScrollNotification>(
      onNotification: _handler.handleScrollNotification,
      child: Listener(
        behavior: .translucent,
        onPointerPanZoomStart: _onPanZoomStart,
        onPointerPanZoomUpdate: _onPanZoomUpdate,
        onPointerPanZoomEnd: _onPanZoomEnd,
        child: widget.child,
      ),
    );
  }
}

class SliverTrackpadBackDetector extends StatefulWidget {
  const SliverTrackpadBackDetector({
    super.key,
    required this.sliver,
    this.canTrigger,
    this.onBack,
  });

  final Widget sliver;
  final ValueGetter<bool>? canTrigger;
  final VoidCallback? onBack;

  @override
  State<SliverTrackpadBackDetector> createState() =>
      _SliverTrackpadBackDetectorState();
}

class _SliverTrackpadBackDetectorState
    extends State<SliverTrackpadBackDetector> {
  final _TrackpadBackHandler _handler = _TrackpadBackHandler();
  ModalRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PlatformUtils.isDesktop) {
      _route = ModalRoute.of(context);
    }
  }

  void _triggerBack() {
    if (!mounted || !_TrackpadBackHandler.canPopRoute(_route)) {
      return;
    }
    if (widget.onBack case final onBack?) {
      onBack();
    } else {
      Navigator.maybePop(context);
    }
  }

  void _handlePointerEvent(PointerEvent event) {
    if (event is PointerPanZoomStartEvent) {
      final eligible =
          _TrackpadBackHandler.canPopRoute(_route) &&
          (widget.canTrigger?.call() ?? true);
      _handler.handlePanZoomStart(event, canTrigger: eligible);
    } else if (event is PointerPanZoomUpdateEvent) {
      _handler.handlePanZoomUpdate(event, _triggerBack);
    } else if (event is PointerPanZoomEndEvent) {
      _handler.handlePanZoomEnd(event, _triggerBack);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformUtils.isDesktop) {
      return widget.sliver;
    }
    return NotificationListener<ScrollNotification>(
      onNotification: _handler.handleScrollNotification,
      child: _SliverTrackpadBackRenderObjectWidget(
        onPointerEvent: _handlePointerEvent,
        child: widget.sliver,
      ),
    );
  }
}

class _SliverTrackpadBackRenderObjectWidget
    extends SingleChildRenderObjectWidget {
  const _SliverTrackpadBackRenderObjectWidget({
    required this.onPointerEvent,
    required super.child,
  });

  final ValueChanged<PointerEvent> onPointerEvent;

  @override
  _RenderSliverTrackpadBack createRenderObject(BuildContext context) {
    return _RenderSliverTrackpadBack(onPointerEvent: onPointerEvent);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverTrackpadBack renderObject,
  ) {
    renderObject.onPointerEvent = onPointerEvent;
  }
}

class _RenderSliverTrackpadBack extends RenderProxySliver {
  _RenderSliverTrackpadBack({required this.onPointerEvent});

  ValueChanged<PointerEvent> onPointerEvent;

  @override
  bool hitTestSelf({
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) => true;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    onPointerEvent(event);
  }
}
