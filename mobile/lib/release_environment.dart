/// Compile-time flavors share code; release tooling binds each flavor to one project.
const appEnvironment = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
void validateReleaseEnvironment(
  String environment,
  bool emulator,
  String actualProject,
  String expectedProject,
) {
  if (!['dev', 'staging', 'prod'].contains(environment)) {
    throw StateError('Unknown APP_ENV');
  }
  if (environment == 'dev') {
    if (!emulator || actualProject != 'demo-stopiq') {
      throw StateError('Dev must use demo emulators');
    }
  } else if (emulator ||
      expectedProject.isEmpty ||
      actualProject != expectedProject ||
      actualProject.startsWith('demo-')) {
    throw StateError('Flavor/Firebase project mismatch');
  }
}
