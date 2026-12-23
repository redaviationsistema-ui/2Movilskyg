import 'dart:io';

bool get isFlutterTestMode => Platform.environment.containsKey('FLUTTER_TEST');
