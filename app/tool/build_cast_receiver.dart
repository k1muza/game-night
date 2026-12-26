// Builds the Google Cast Custom Web Receiver from the browser quest display.
//
//   dart run tool/build_cast_receiver.dart [output-dir]
//
// Output (default build/cast_receiver/) is a static site to host over HTTPS
// and register in the Cast SDK Developer Console; see docs/cast-to-tv.md.
// The receiver is the same page as the browser display (assets/quest/web)
// plus the Cast receiver SDK and cast_receiver/receiver.js, which swaps the
// HTTP long-poll for Cast messages. Map art and routes are copied alongside
// because a Cast receiver cannot load files from the phone.
import 'dart:io';

const cafSdk =
    'https://www.gstatic.com/cast/sdk/libs/caf_receiver/v3/cast_receiver_framework.js';

void main(List<String> args) {
  final out = Directory(args.isEmpty ? 'build/cast_receiver' : args.first);
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);

  final web = Directory('assets/quest/web');
  final page = File('${web.path}/index.html').readAsStringSync();
  const marker = '<script src="board.js"></script>';
  if (!page.contains(marker)) {
    stderr.writeln('index.html no longer loads board.js; update this tool.');
    exit(1);
  }
  final receiverPage = page
      .replaceFirst(
        '<title>Game Night · Quest</title>',
        '<title>Game Night · Quest (Cast)</title>',
      )
      .replaceFirst(
        marker,
        '<script src="$cafSdk"></script>\n'
        '$marker\n'
        '<script src="receiver.js"></script>',
      );
  File('${out.path}/index.html').writeAsStringSync(receiverPage);

  var files = 1, bytes = receiverPage.length;
  void copy(String from, String to) {
    final dest = File('${out.path}/$to')..parent.createSync(recursive: true);
    File(from).copySync(dest.path);
    files++;
    bytes += dest.lengthSync();
  }

  for (final f in ['board.js', 'scoreboard.js', 'headrush.js', 'display.js', 'display.css']) {
    copy('${web.path}/$f', f);
  }
  copy('${web.path}/fonts/Cinzel.ttf', 'fonts/Cinzel.ttf');
  copy('${web.path}/fonts/OFL-Cinzel.txt', 'fonts/OFL-Cinzel.txt');
  for (final f in ['BricolageGrotesque-ExtraBold', 'Inter-Bold']) {
    copy('assets/fonts/$f.ttf', 'fonts/$f.ttf');
  }
  for (final f in ['OFL-BricolageGrotesque', 'OFL-Inter']) {
    copy('assets/fonts/$f.txt', 'fonts/$f.txt');
  }
  copy('cast_receiver/receiver.js', 'receiver.js');
  for (final f in Directory('assets/quest/maps').listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    // Thumbnails are for the phone's setup screen only.
    if (name.endsWith('.route.json') ||
        (name.endsWith('.webp') && !name.contains('-thumb'))) {
      copy(f.path, 'maps/$name');
    }
  }
  stdout.writeln(
    'Cast receiver: $files files, ${(bytes / 1024 / 1024).toStringAsFixed(1)} MB '
    'in ${out.path}',
  );
}
