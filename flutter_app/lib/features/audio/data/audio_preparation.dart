import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'audio_catalogue_db.dart';

class AudioPreparationController extends ChangeNotifier {
  AudioPreparationController({required this.assets});

  final AssetBundle assets;
  Future<AudioCatalogueDb?>? _opening;
  AudioCatalogueDb? _database;
  bool _disposed = false;
  double progress = 0;
  String status = 'Opening audio catalogue…';
  String subtitle = '';
  String? error;
  bool get ready => _database != null;

  Future<AudioCatalogueDb?> open() {
    if (_disposed) return Future<AudioCatalogueDb?>.value();
    return _opening ??= _open();
  }

  Future<AudioCatalogueDb?> _open() async {
    final AudioCatalogueDb? database = await AudioCatalogueDb.openBundled(
      assets,
      onProgress: (double value, String label, String detail) {
        if (_disposed) return;
        progress = value;
        status = label;
        subtitle = detail;
        notifyListeners();
      },
    );
    if (_disposed) {
      await database?.close();
      return null;
    }
    _database = database;
    if (database == null) {
      _opening = null;
      error = 'The full catalogue could not open.';
    } else {
      progress = 1;
      error = null;
    }
    notifyListeners();
    return database;
  }

  Future<void> retry() async {
    error = null;
    await open();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_database?.close());
    super.dispose();
  }
}
