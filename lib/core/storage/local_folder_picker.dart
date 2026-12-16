import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'audio_folders.dart';

/// Handles storage permission requests and native directory picking.
class LocalFolderPickerService {
  const LocalFolderPickerService();

  Future<void> requireAudioAccess() async {
    if (Platform.isAndroid && !await AudioFolders.readLocalAudio()) {
      throw StateError('请在应用权限中允许访问本地音频');
    }
  }

  Future<String?> pickAudioDirectory({
    String dialogTitle = '选择有声书目录',
  }) async {
    await requireAudioAccess();
    final selected = await FilePicker.getDirectoryPath(
      dialogTitle: dialogTitle,
    );
    if (selected == null || selected.trim().isEmpty) {
      return null;
    }
    return selected.trim();
  }
}
