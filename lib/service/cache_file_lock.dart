Future<void> _tail = Future<void>.value();

/// Runs cache-file writes one at a time. The offline downloads run in
/// parallel and several share a file, so unguarded writes overwrite each
/// other and silently lose data.
Future<T> withCacheFileLock<T>(Future<T> Function() action) {
  final result = _tail.then((_) => action());
  _tail = result.then<void>((_) {}, onError: (_) {});
  return result;
}
