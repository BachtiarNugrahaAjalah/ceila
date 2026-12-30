import 'package:flutter/material.dart';

/// A formatted number whose digits roll like an odometer when it changes.
class RollingNumber extends StatefulWidget {
  final String text;
  final TextStyle? style;

  const RollingNumber(this.text, {super.key, this.style});

  @override
  State<RollingNumber> createState() => _RollingNumberState();
}

class _RollingNumberState extends State<RollingNumber>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    value: 1,
  );
  late final Animation<double> _roll = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late String _from = widget.text;

  @override
  void didUpdateWidget(RollingNumber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;
    _from = oldWidget.text;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Matches characters from the right, so ones roll into ones.
  int? _previousDigit(int index) {
    final i = _from.length - (widget.text.length - index);
    return i < 0 ? null : int.tryParse(_from[i]);
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])
            .merge(widget.style),
        maxLines: 1,
        child: AnimatedBuilder(
          animation: _roll,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < text.length; i++) _character(text, i),
            ],
          ),
        ),
      ),
    );
  }

  Widget _character(String text, int index) {
    final digit = int.tryParse(text[index]);
    final previous = digit == null ? null : _previousDigit(index);
    if (digit == null || previous == null || previous == digit) {
      return Text(text[index]);
    }
    final position = previous + (digit - previous) * _roll.value;
    final lower = position.floor();
    final offset = position - lower;
    if (offset == 0) return Text('$lower');
    return ClipRect(
      child: Stack(
        children: [
          FractionalTranslation(
            translation: Offset(0, -offset),
            child: Text('$lower'),
          ),
          FractionalTranslation(
            translation: Offset(0, 1 - offset),
            child: Text('${lower + 1}'),
          ),
        ],
      ),
    );
  }
}
