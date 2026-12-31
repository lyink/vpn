// Finishes the project on your computer: dart run tool/setup.dart
//
// 1. Asks Flutter for the platform files that match your Flutter version.
//    Files that already exist are kept.
// 2. Adds the WireGuard library to the Android build.
// Running it twice is safe.
import 'dart:io';

const tunnel = 'com.wireguard.android:tunnel:1.0.20260102';
const desugar = 'com.android.tools:desugar_jdk_libs:2.1.5';

Future<void> main() async {
  await run('flutter', [
    'create', '--platforms=android,ios', '--org', 'tz.co.ngaovpn', '--project-name', 'ngao_vpn', '.', //
  ]);
  patchGradle();
  await run('flutter', ['pub', 'get']);
  stdout.writeln('\nReady. Start the demo with: flutter run');
}

Future<void> run(String command, List<String> args) async {
  final process = await Process.start(command, args, runInShell: true, mode: ProcessStartMode.inheritStdio);
  final code = await process.exitCode;
  if (code != 0) {
    stderr.writeln('"$command ${args.join(' ')}" failed.');
    exit(code);
  }
}

void patchGradle() {
  final kts = File('android/app/build.gradle.kts');
  final groovy = File('android/app/build.gradle');
  final kotlin = kts.existsSync();
  final file = kotlin ? kts : groovy;
  var text = file.readAsStringSync();
  if (text.contains('com.wireguard.android:tunnel')) return;

  final compile = RegExp(r'compileOptions\s*\{');
  final minSdk = RegExp(r'minSdk(Version)?\s*=?\s*flutter\.minSdkVersion');
  if (!compile.hasMatch(text) || !minSdk.hasMatch(text)) {
    stderr.writeln('${file.path} looks different from what this script expects.\n'
        'Add these by hand: minSdk 24, core library desugaring, and\n  $tunnel\n  $desugar');
    exit(1);
  }
  text = text
      .replaceFirstMapped(
          compile,
          (m) => '${m[0]}\n        '
              '${kotlin ? 'isCoreLibraryDesugaringEnabled = true' : 'coreLibraryDesugaringEnabled = true'}')
      .replaceFirst(minSdk, kotlin ? 'minSdk = maxOf(24, flutter.minSdkVersion)' : 'minSdk = Math.max(24, flutter.minSdkVersion)');
  text += kotlin
      ? '\ndependencies {\n    implementation("$tunnel")\n    coreLibraryDesugaring("$desugar")\n}\n'
      : "\ndependencies {\n    implementation '$tunnel'\n    coreLibraryDesugaring '$desugar'\n}\n";
  file.writeAsStringSync(text);
  stdout.writeln('Added WireGuard to ${file.path}');
}
