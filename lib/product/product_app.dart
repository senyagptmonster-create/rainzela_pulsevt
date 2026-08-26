import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/brand.dart';
import '../app/store.dart';
import '../app/theme.dart';

/// Move clock. Two halves of the screen, each one a button — tapping your
/// side stops your clock and starts the opponent's.
class ProductApp extends StatefulWidget {
  const ProductApp({super.key});

  @override
  State<ProductApp> createState() => _ProductAppState();
}

class _ProductAppState extends State<ProductApp> {
  static const _kMinutes = 'cc_minutes';
  static const _kIncrement = 'cc_increment';

  int _startMinutes = 5;
  int _increment = 3;
  bool _ready = false;

  /// Остаток в миллисекундах: секунда слишком груба для блица
  late List<int> _left;
  final List<int> _moves = [0, 0];
  int? _active;
  Timer? _ticker;
  DateTime? _since;

  @override
  void initState() {
    super.initState();
    _left = [0, 0];
    _restore();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _restore() async {
    final minutes = await Store.getInt(_kMinutes, fallback: 5);
    final inc = await Store.getInt(_kIncrement, fallback: 3);
    if (!mounted) return;
    setState(() {
      _startMinutes = minutes.clamp(1, 60);
      _increment = inc.clamp(0, 30);
      _left = [_startMinutes * 60000, _startMinutes * 60000];
      _ready = true;
    });
  }

  bool get _running => _ticker != null;
  bool get _finished => _left[0] <= 0 || _left[1] <= 0;

  void _reset() {
    _ticker?.cancel();
    _ticker = null;
    _since = null;
    setState(() {
      _left = [_startMinutes * 60000, _startMinutes * 60000];
      _moves[0] = 0;
      _moves[1] = 0;
      _active = null;
    });
  }

  /// Тап по своей половине: своё время останавливается, ход переходит.
  void _press(int side) {
    if (_finished) return;

    if (_active == null) {
      // Первый тап запускает часы соперника, а не свои
      setState(() => _active = 1 - side);
      _startTicking();
      HapticFeedback.selectionClick();
      return;
    }
    if (_active != side) return;

    _commit();
    setState(() {
      _left[side] += _increment * 1000;
      _moves[side]++;
      _active = 1 - side;
    });
    HapticFeedback.selectionClick();
  }

  void _startTicking() {
    _since = DateTime.now();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      final side = _active;
      final since = _since;
      if (side == null || since == null) return;
      final spent = DateTime.now().difference(since).inMilliseconds;
      setState(() {
        final remaining = _left[side] - spent;
        if (remaining <= 0) {
          _left[side] = 0;
          _ticker?.cancel();
          _ticker = null;
          _active = null;
          HapticFeedback.heavyImpact();
        }
      });
    });
  }

  /// Списываем со счётчика фактически потраченное и переставляем точку отсчёта.
  void _commit() {
    final side = _active;
    final since = _since;
    if (side == null || since == null) return;
    final spent = DateTime.now().difference(since).inMilliseconds;
    _left[side] = (_left[side] - spent).clamp(0, 1 << 31);
    _since = DateTime.now();
  }

  void _pause() {
    if (!_running) return;
    _commit();
    _ticker?.cancel();
    _ticker = null;
    setState(() {});
  }

  int _display(int side) {
    if (_active == side && _since != null) {
      final spent = DateTime.now().difference(_since!).inMilliseconds;
      return (_left[side] - spent).clamp(0, 1 << 31);
    }
    return _left[side];
  }

  String _clock(int ms) {
    final total = ms ~/ 1000;
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    if (total < 20) {
      // На последних секундах десятые важнее минут
      return '$s.${((ms % 1000) ~/ 100)}';
    }
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return Scaffold(
        backgroundColor: cBg,
        body: Center(child: CircularProgressIndicator(color: cAccent)),
      );
    }

    return Scaffold(
      backgroundColor: cBg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _half(0, flipped: true)),
            _controls(),
            Expanded(child: _half(1)),
          ],
        ),
      ),
    );
  }

  Widget _half(int side, {bool flipped = false}) {
    final ms = _display(side);
    final isActive = _active == side;
    final dead = ms <= 0;

    final content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _press(side),
      child: Container(
        width: double.infinity,
        color: dead
            ? cWrong.withValues(alpha: 0.18)
            : (isActive ? cAlt.withValues(alpha: 0.12) : Colors.transparent),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              dead ? 'FLAG' : (isActive ? 'YOUR MOVE' : 'WAITING'),
              style: AppTheme.text(
                12,
                color: dead ? cWrong : (isActive ? cAlt : AppTheme.textMuted),
                weight: FontWeight.w700,
                spacing: 2,
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  _clock(ms),
                  style: TextStyle(
                    fontFamily: kDisplayFont,
                    fontSize: 88,
                    height: 1.0,
                    color: dead ? cWrong : AppTheme.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${_moves[side]} moves',
              style: AppTheme.text(12.5, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );

    // Верхняя половина развёрнута — часы читаются с обеих сторон стола
    return flipped ? RotatedBox(quarterTurns: 2, child: content) : content;
  }

  Widget _controls() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: AppTheme.border),
          bottom: BorderSide(color: AppTheme.border),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: _reset,
            icon: const Icon(Icons.refresh_rounded),
            color: cAlt,
            tooltip: 'Reset',
          ),
          IconButton(
            onPressed: _running ? _pause : null,
            icon: const Icon(Icons.pause_rounded),
            color: cAlt,
            tooltip: 'Pause',
          ),
          const Spacer(),
          // FittedBox: на узком экране два регулятора рядом с кнопками
          // иначе выходят за край на добрых полсотни пикселей
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
          _stepper('MIN', '$_startMinutes', (d) {
            if (_active != null) return;
            final next = (_startMinutes + d).clamp(1, 60);
            setState(() {
              _startMinutes = next;
              _left = [next * 60000, next * 60000];
            });
            Store.setInt(_kMinutes, next);
          }),
          const SizedBox(width: 6),
          _stepper('INC', '$_increment', (d) {
            if (_active != null) return;
            final next = (_increment + d).clamp(0, 30);
            setState(() => _increment = next);
            Store.setInt(_kIncrement, next);
          }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepper(String label, String value, ValueChanged<int> onChange) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTheme.text(10, color: AppTheme.textMuted, spacing: 1.2),
        ),
        IconButton(
          onPressed: () => onChange(-1),
          icon: const Icon(Icons.remove, size: 16),
          color: AppTheme.textSecondary,
          visualDensity: VisualDensity.compact,
        ),
        Text(
          value,
          style: AppTheme.text(
            15,
            weight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
        IconButton(
          onPressed: () => onChange(1),
          icon: const Icon(Icons.add, size: 16),
          color: AppTheme.textSecondary,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
}
