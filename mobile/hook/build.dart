import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// Compiles rust/ for the phone (and for `flutter test`) as part of every build.
void main(List<String> args) => build(args, (input, output) => const RustBuilder(assetName: 'data/board/engine.dart').run(input: input, output: output));
