import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The fan icon, turning clockwise while [spinning] is true and staying
/// still otherwise.
class SpinningFanIcon extends StatefulWidget {
  final bool spinning;

  const SpinningFanIcon({super.key, required this.spinning});

  @override
  State<SpinningFanIcon> createState() => _SpinningFanIconState();
}

class _SpinningFanIconState extends State<SpinningFanIcon>
    with SingleTickerProviderStateMixin {
  // One turn per second.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _controller.repeat();
  }

  @override
  void didUpdateWidget(SpinningFanIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning == oldWidget.spinning) return;

    if (widget.spinning) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: const Icon(Symbols.mode_fan, fill: 1),
    );
  }
}
