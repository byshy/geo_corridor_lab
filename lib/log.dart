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
    if (directory == null && Platform.isAndroid) {
      final documents = await getApplicationDocumentsDirectory();
      final old = Directory('${documents.path}/logs');
      moveOld(role, old, folder);
      // The background handler may not run for days.
      if (role == 'app') moveOld('bg', old, folder);
    }
    try {
      if (file.existsSync() && file.lengthSync() > _maxBytes) {
        file.renameSync('${folder.path}/$role.old.log');
      }
    } on FileSystemException {
      // Goes on in the same file.
    }
    _instance = FileLog._(file, role);
    if (Platform.isAndroid) {
      _letComputerRead(file);
      for (final other in folder.listSync().whereType<File>()) {
        _letComputerRead(other);
      }
    }
  }

  /// Android gives new files to the app alone. Their group, in this folder, is
  /// the one adb is in.
  static void _letComputerRead(File file) {
    const groupMayRead = 0x20;
    try {
      if (!file.existsSync()) file.createSync();
      if (file.statSync().mode & groupMayRead != 0) return;
      Process.runSync('/system/bin/chmod', ['660', file.path]);
    } on IOException {
      // Only tool/pull_log.py needs it.
    }
  }

  /// Earlier versions of the lab kept the log of [role] in [from].
  static void moveOld(String role, Directory from, Directory to) {
    if (from.path == to.path) return;
    for (final name in ['$role.old.log', '$role.log']) {
      try {
        final old = File('${from.path}/$name');
        final target = File('${to.path}/$name');
        if (!old.existsSync() || target.existsSync()) continue;
        // Another disk for Android, so it cannot be renamed.
        old.copySync(target.path);
        old.deleteSync();
      } on FileSystemException {
        // Stays where it is.
      }
    }
  }

  /// Where tool/pull_log.py can read it from a computer, also in release mode.
  static Future<Directory> _directory() async {
    final test = _testDirectory;
    if (test == null && Platform.isAndroid) {
      try {
        final shared = await getExternalStorageDirectory();
        if (shared != null) {
          return await Directory('${shared.path}/logs').create(recursive: true);
        }
      } on Exception {
        // The private folder is always there.
      }
    }
    // On iOS the files are also visible in the Files app.
    final base = test ?? await getApplicationDocumentsDirectory();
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
      // Not deleted: the background handler may have it open, and a new file
      // would not be readable for a computer.
      file.writeAsStringSync('');
    }
  }
}
