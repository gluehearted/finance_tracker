import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'models.dart';
import 'theme.dart';

enum KosiMotion {
  greeting(820),
  income(700),
  expense(540),
  transfer(760),
  pending(650);

  final int milliseconds;
  const KosiMotion(this.milliseconds);

  static KosiMotion? fromType(String? type) => switch (type) {
    'income' => income,
    'expense' => expense,
    'transfer' => transfer,
    _ => null,
  };

  static KosiMotion? fromPending(PendingMutation? pending) {
    return switch (pending?.path) {
      '/transactions/transfer' => transfer,
      '/transactions' => switch (pending?.payload['type']) {
        final String type => fromType(type),
        _ => null,
      },
      _ => null,
    };
  }
}

class Kosi extends StatefulWidget {
  final double size;
  final KosiMotion? motion;
  const Kosi({super.key, required this.size, this.motion});

  @override
  State<Kosi> createState() => _KosiState();
}

class _KosiState extends State<Kosi> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  bool _animated = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_animated && widget.motion != null) {
      _play();
    }
  }

  @override
  void didUpdateWidget(Kosi oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.motion == widget.motion) return;
    _controller.stop();
    _controller.value = 0;
    _animated = false;
    if (widget.motion != null && !MediaQuery.disableAnimationsOf(context)) {
      _play();
    }
  }

  void _play() {
    _animated = true;
    _controller.duration = Duration(milliseconds: widget.motion!.milliseconds);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final motion = widget.motion;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: AnimatedBuilder(
          animation: _controller,
          child: Image.asset(
            'assets/kosi.png',
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
          builder: (context, portrait) {
            final t = _controller.value;
            final lift = math.sin(t * math.pi);
            final swing = math.sin(t * 2 * math.pi);
            final (y, angle) = switch (motion) {
              KosiMotion.greeting => (-lift * size * .08, swing * .10),
              KosiMotion.income => (-lift * size * .12, swing * .06),
              KosiMotion.expense => (lift * size * .025, lift * .10),
              KosiMotion.transfer => (-lift * size * .035, swing * .09),
              _ => (0.0, 0.0),
            };
            final coinPosition = switch (motion) {
              KosiMotion.income => (size * .55, size * (.16 + t * .46)),
              KosiMotion.expense => (
                size * (.55 + t * .27),
                size * (.54 - lift * .26),
              ),
              KosiMotion.transfer => (
                size * (.12 + t * .68),
                size * (.54 - lift * .29),
              ),
              _ => null,
            };
            return Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Transform.translate(
                    offset: Offset(0, y),
                    child: Transform.rotate(angle: angle, child: portrait),
                  ),
                ),
                if (coinPosition != null && t > 0 && t < 1)
                  Positioned(
                    left: coinPosition.$1,
                    top: coinPosition.$2,
                    child: Icon(
                      Icons.monetization_on,
                      color: KucingPalette.gold.background,
                      size: size * .20,
                    ),
                  ),
                if (motion == KosiMotion.pending)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Transform.scale(
                      scale: 1 + lift * .16,
                      child: Icon(
                        Icons.schedule,
                        size: size * .30,
                        color: context.palette.pending.foreground,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
