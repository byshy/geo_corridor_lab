import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Writes everything to a file at once, so that nothing is lost when the app
/// is killed. The app and the background handler each have their own file,
/// because they run at the same time. [export] puts them together.
class FileLog {
  FileLog._(this._file, this._role);

  static const _maxBytes = 8 * 1024 * 1024;

  static FileLog? _instance;
  static Directory? _testDirectory;

  final File _file;
  final String _role;

  /// Opens the log of this isolate. [role] is `app` or `bg`.
  static Future<void> open(String role, {Directory? directory}) async {
    _testDirectory = directory;
    final folder = await _directory();
    final file = File('${folder.path}/$role.log');
    try {
      if (file.existsSync() && file.lengthSync() > _maxBytes) {
        file.renameSync('${folder.path}/$role.old.log');
      }
    } on FileSystemException {
      // Goes on in the same file.
    }
    _instance = FileLog._(file, role);
  }

  static Future<Directory> _directory() async {
    // Documents, so that on iOS the files are also visible in the Files app.
    final base = _testDirectory ?? await getApplicationDocumentsDirectory();
    return Directory('${base.path}/logs').create(recursive: true);
  }

  /// [kind] is what the log page filters on. Never throws.
  static void add(String kind, Object? message) {
    final log = _instance;
    final line =
        '${stamp(DateTime.now())} [${log?._role ?? '?'} $pid] '
        '${kind.padRight(8)} ${'$message'.replaceAll('\n', ' | ')}';
    // ignore: avoid_print
    print('LAB $line');
    try {
      log?._file.writeAsStringSync('$line\n', mode: FileMode.append);
    } on FileSystemException {
      // Nothing more can be done.
    }
  }

  static void error(String where, Object error, [StackTrace? stack]) =>
      add('ERROR', '$where: $error${stack == null ? '' : '\n$stack'}');

  static String stamp(DateTime time) {
    final offset = time.timeZoneOffset;
    String two(int n) => n.abs().toString().padLeft(2, '0');
    final millis = time.toIso8601String().substring(0, 23);
    return '$millis${offset.isNegative ? '-' : '+'}'
        '${two(offset.inHours)}:${two(offset.inMinutes % 60)}';
  }

  /// All lines of all files, in the order in which they happened.
  static Future<List<String>> lines() async {
    final all = <(int, int, String)>[];
    final folder = await _directory();
    for (final file in folder.listSync().whereType<File>()) {
      if (!file.path.endsWith('.log')) continue;
      var time = 0;
      for (final line in file.readAsStringSync().split('\n')) {
        if (line.isEmpty) continue;
        final space = line.indexOf(' ');
        final parsed = space < 0
            ? null
            : DateTime.tryParse(line.substring(0, space));
        time = parsed?.millisecondsSinceEpoch ?? time;
        all.add((time, all.length, line));
      }
    }
    all.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2 - b.$2);
    return [for (final (_, _, line) in all) line];
  }

  /// Writes one file with [header] and all lines, for sharing.
  static Future<File> export(String header) async {
    final now = DateTime.now();
    final name = now
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(':', '-')
        .replaceAll('T', '_');
    final folder = _testDirectory ?? await getTemporaryDirectory();
    final file = File('${folder.path}/geo_corridor_lab_$name.txt');
    return file.writeAsString('$header\n\n${(await lines()).join('\n')}\n');
  }

  static Future<void> clear() async {
    for (final file in (await _directory()).listSync().whereType<File>()) {
      file.deleteSync();
    }
  }
}
