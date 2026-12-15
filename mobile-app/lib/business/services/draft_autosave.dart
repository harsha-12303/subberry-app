import 'dart:async';

class DraftAutosave {
  DraftAutosave(this._persist, this._onError);

  final Future<void> Function(Map<String, String>) _persist;
  final void Function(Object) _onError;
  Timer? _timer;
  Map<String, String>? _queued;
  Future<void> _pending = Future.value();

  void schedule(Map<String, String> values) {
    _queued = values;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 900), flush);
  }

  Future<void> save(Map<String, String> values) {
    _timer?.cancel();
    _queued = null;
    final write = _pending.then((_) => _persist(values));
    _pending = write.then((_) {}, onError: (Object _) {});
    return write;
  }

  void flush() {
    if (_queued case final values?) {
      unawaited(save(values).catchError(_onError));
    }
  }

  Future<void> discard() {
    _timer?.cancel();
    _queued = null;
    return _pending;
  }
}
