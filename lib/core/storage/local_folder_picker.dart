import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';

/// Handles storage permission requests and native directory picking.
class LocalFolderPickerService {
  const LocalFolderPickerService();

  Future<String?> pickAudioDirectory({
    String dialogTitle = '选择有声书目录',
  }) async {
    if (Platform.isAndroid) {
      await _ensureAndroidAudioPermission();
    }
    final selected = await FilePicker.getDirectoryPath(
      dialogTitle: dialogTitle,
    );
    if (selected == null || selected.trim().isEmpty) {
      return null;
    }
    return selected.trim();
  }

  Future<void> _ensureAndroidAudioPermission() async {
    try {
      final audioStatus = await Permission.audio.status;
      if (audioStatus.isGranted) return;
      final requestedAudio = await Permission.audio.request();
      if (requestedAudio.isGranted) return;

      final storageStatus = await Permission.storage.status;
      if (!storageStatus.isGranted) {
        await Permission.storage.request();
      }
    } catch (_) {
      // Ignore permission channel errors on unsupported/test platforms.
    }
  }
}
