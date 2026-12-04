import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq/release_environment.dart';

void main() {
  test(
    'release flavors fail closed on mismatched project or emulator routing',
    () {
      validateReleaseEnvironment('dev', true, 'demo-stopiq', '');
      validateReleaseEnvironment(
        'staging',
        false,
        'school-stage',
        'school-stage',
      );
      expect(
        () => validateReleaseEnvironment('dev', false, 'real', ''),
        throwsStateError,
      );
      expect(
        () =>
            validateReleaseEnvironment('staging', false, 'production', 'stage'),
        throwsStateError,
      );
      expect(
        () => validateReleaseEnvironment(
          'prod',
          true,
          'demo-stopiq',
          'demo-stopiq',
        ),
        throwsStateError,
      );
      expect(
        () => validateReleaseEnvironment('other', false, 'project', 'project'),
        throwsStateError,
      );
    },
  );
}
