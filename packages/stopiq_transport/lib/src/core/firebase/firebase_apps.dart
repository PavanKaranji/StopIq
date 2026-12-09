import 'package:firebase_core/firebase_core.dart';

/// Single-flight initialization: Dart check-then-create is otherwise racy.
/// Firebase.initializeApp also hydrates native apps after a hot restart.
class FirebaseApps {
  static final Map<String, Future<FirebaseApp>> _pending = {};
  static Future<FirebaseApp> getOrCreate({
    String name = '[DEFAULT]',
    FirebaseOptions? options,
  }) => _pending.putIfAbsent(
    name,
    () => _get(name, options).whenComplete(() {
      _pending.remove(name);
    }),
  );

  static Future<FirebaseApp> _get(String name, FirebaseOptions? options) async {
    FirebaseApp? existing;
    try {
      existing = Firebase.app(name);
    } on FirebaseException catch (e) {
      if (e.code != 'no-app') rethrow;
    }
    if (existing != null) {
      if (options != null &&
          (existing.options.projectId != options.projectId ||
              existing.options.appId != options.appId)) {
        throw StateError('Firebase app configuration mismatch for $name');
      }
      return existing;
    }
    return Firebase.initializeApp(name: name, options: options);
  }
}
