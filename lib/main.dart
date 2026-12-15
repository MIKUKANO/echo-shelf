import 'dart:async';
import 'package:flutter/material.dart';

import 'app/app_controller.dart';
import 'app/echo_shelf_app.dart';
import 'core/player/just_audio_engine.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final engine = JustAudioEngine();
  final controller = AppController(audioEngine: engine);
  unawaited(engine.initialize());
  runApp(EchoShelfApp(controller: controller, ownsController: true));
}
