import 'dart:io';

import 'package:sherpa_onnx/sherpa_onnx.dart';

void initSherpaBindings() {
  if (Platform.isIOS || Platform.isAndroid) {
    initBindings();
  }
}
