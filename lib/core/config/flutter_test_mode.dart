import 'flutter_test_mode_stub.dart'
    if (dart.library.io) 'flutter_test_mode_io.dart'
    as implementation;

bool get isFlutterTestMode => implementation.isFlutterTestMode;
