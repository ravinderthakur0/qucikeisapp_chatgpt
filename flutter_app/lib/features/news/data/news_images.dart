import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../../core/data/quickies_store.dart';

class NewsImages {
  NewsImages(this.store, this.databasePath);

  final DocumentStore store;
  final String? databasePath;
  static final _temporary = Expando<Directory>();
  Directory? _opened;

  void open() {
    if (_opened != null) return;
    final path = databasePath;
    _opened = path == null
        ? (_temporary[store] ??= Directory.systemTemp.createTempSync('quickies-news-images-'))
        : (Directory(p.join(p.dirname(path), 'validated-news-images-v1'))
            ..createSync(recursive: true));
  }

  static String _key(Uri url) =>
      sha256.convert(utf8.encode(url.toString())).toString();

  File? _file(Uri url) => _opened == null
      ? null
      : File(p.join(_opened!.path, '${_key(url)}.image'));

  bool has(Uri? url) {
    if (url == null) return false;
    try {
      return (_file(url)?.statSync().size ?? 0) > 0;
    } on FileSystemException {
      return false;
    }
  }

  ImageProvider? provider(Uri? url) {
    final file = url == null ? null : _file(url);
    return file == null
        ? null
        : ResizeImage(
            FileImage(file),
            width: 960,
            height: 960,
            policy: ResizeImagePolicy.fit,
            allowUpscaling: false,
          );
  }

  Future<void> save(Uri url, Uint8List bytes) async {
    open();
    final file = _file(url)!;
    final staging = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      await staging.writeAsBytes(bytes, flush: true);
      await staging.rename(file.path);
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  Future<void> invalidate(Uri url) async {
    final image = provider(url);
    if (image != null) await image.evict();
    final file = _file(url);
    if (file != null && await file.exists()) await file.delete();
  }

  Future<void> warm(Uri? url) async {
    final image = provider(url);
    if (image == null) return;
    final stream = image.resolve(ImageConfiguration.empty);
    final done = Completer<void>();
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        info.dispose();
        if (!done.isCompleted) done.complete();
      },
      onError: (_, _) {
        if (!done.isCompleted) done.complete();
      },
    );
    stream.addListener(listener);
    try {
      await done.future.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      // Warming is optional. The reader still waits for the real first frame.
    } finally {
      stream.removeListener(listener);
    }
  }

  Future<void> prune(Iterable<Uri> retained) async {
    open();
    final directory = _opened!;
    final protected = retained.map((url) => '${_key(url)}.image').toSet();
    final cutoff = DateTime.now().subtract(const Duration(days: 8));
    await for (final entity in directory.list()) {
      if (entity is! File || protected.contains(p.basename(entity.path))) continue;
      try {
        if ((await entity.lastModified()).isBefore(cutoff)) await entity.delete();
      } on FileSystemException {
        // A concurrent reader or cache cleanup may already have handled it.
      }
    }
  }
}
