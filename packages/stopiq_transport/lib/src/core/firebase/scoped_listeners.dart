import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Owns UI read subscriptions, not the driver's native GPS capture/upload queue.
/// Planned auth changes await cancellation before invalidating server authority.
class ScopedListeners extends ChangeNotifier {
  bool paused = false;
  Future<void>? _pausing;
  final Set<Future<void> Function()> _cancel = {};

  Stream<T> watch<T>(Stream<T> Function() source) {
    late StreamController<T> output;
    StreamSubscription<T>? input;
    Future<void>? cancellation;
    Future<void> cancel() => cancellation ??= () async {
      _cancel.remove(cancel);
      await input?.cancel();
      if (!output.isClosed) unawaited(output.close());
    }();
    output = StreamController<T>(
      onListen: () {
        if (paused) {
          unawaited(output.close());
          return;
        }
        _cancel.add(cancel);
        try {
          input = source().listen(
            output.add,
            onError: output.addError,
            onDone: () {
              _cancel.remove(cancel);
              unawaited(output.close());
            },
          );
        } catch (e, st) {
          output.addError(e, st);
          unawaited(cancel());
        }
      },
      onCancel: cancel,
    );
    return output.stream;
  }

  Future<void> pause() {
    if (_pausing != null) return _pausing!;
    paused = true;
    final pending = _cancel.toList();
    notifyListeners();
    return _pausing = Future.wait(
      pending.map((cancel) => cancel()),
    ).then<void>((_) {}).whenComplete(() => _pausing = null);
  }

  void resume() {
    paused = false;
    notifyListeners();
  }

  @override
  void dispose() {
    paused = true;
    for (final cancel in _cancel.toList()) {
      unawaited(cancel());
    }
    super.dispose();
  }
}

final scopedListenersProvider = ChangeNotifierProvider<ScopedListeners>(
  (ref) => ScopedListeners(),
);

extension ScopedReadStream<T> on Stream<T> {
  Stream<T> scoped(ScopedListeners owner) => owner.watch(() => this);
}
