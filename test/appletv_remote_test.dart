import 'package:diapason/services/tvos/appletv_remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tvos/flutter_tvos.dart';

void main() {
  late List<LogicalKeyboardKey> sent;
  late AppleTvRemote remote;

  setUp(() {
    sent = [];
    remote = AppleTvRemote(onArrow: sent.add);
  });

  void touch(TvRemoteTouchPhase phase, [double x = 0, double y = 0]) =>
      remote.onTouch(TvRemoteTouchEvent(phase: phase, x: x, y: y));

  void drag(Offset from, Offset to, {int samples = 20}) {
    for (var i = 1; i <= samples; i++) {
      final point = Offset.lerp(from, to, i / samples)!;
      touch(TvRemoteTouchPhase.move, point.dx, point.dy);
    }
  }

  test('a thumb that only settles moves nothing', () {
    touch(TvRemoteTouchPhase.started);
    drag(Offset.zero, const Offset(0.3, 0.2));
    touch(TvRemoteTouchPhase.ended);
    expect(sent, isEmpty);
  });

  test('a swipe steps once for each stretch travelled', () {
    touch(TvRemoteTouchPhase.started, -0.8, 0);
    drag(const Offset(-0.8, 0), const Offset(-0.2, 0.05));
    expect(sent, [LogicalKeyboardKey.arrowRight]);
    drag(const Offset(-0.2, 0.05), const Offset(0.5, 0.1));
    expect(sent, [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowRight]);
  });

  test('a swipe keeps to its axis through some drift', () {
    touch(TvRemoteTouchPhase.started, 0, -0.9);
    drag(const Offset(0, -0.9), const Offset(0, -0.2));
    drag(const Offset(0, -0.2), const Offset(0.6, 0.65));
    expect(sent, [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowDown]);
  });

  test('up and down take more travel than sideways', () {
    touch(TvRemoteTouchPhase.started);
    drag(Offset.zero, const Offset(0, 0.55));
    touch(TvRemoteTouchPhase.ended);
    expect(sent, isEmpty);
    touch(TvRemoteTouchPhase.started);
    drag(Offset.zero, const Offset(0.55, 0));
    expect(sent, [LogicalKeyboardKey.arrowRight]);
  });

  test('nothing comes of a touch once it has clicked', () {
    touch(TvRemoteTouchPhase.started);
    touch(TvRemoteTouchPhase.clickStart);
    drag(Offset.zero, const Offset(1, 0));
    touch(TvRemoteTouchPhase.clickEnd);
    drag(const Offset(1, 0), const Offset(-1, 0));
    expect(sent, isEmpty);
  });

  testWidgets('the arrow sent moves the focus', (tester) async {
    final first = FocusNode(), second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            TextButton(focusNode: first, autofocus: true, onPressed: () {}, child: const Text('one')),
            TextButton(focusNode: second, onPressed: () {}, child: const Text('two')),
          ],
        ),
      ),
    );
    await tester.pump();
    AppleTvRemote.sendArrow(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(second.hasPrimaryFocus, isTrue);
  });
}
