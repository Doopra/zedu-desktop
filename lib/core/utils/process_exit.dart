import 'dart:ffi';
import 'dart:io';

/// Ends the process with [code] at once.
///
/// On Windows, dart:io's exit() can crash while plugins tear down, which hides
/// the exit code, so the process is terminated directly instead. Flush any
/// output before calling this.
void quitProcess(int code) {
  if (Platform.isWindows) {
    final kernel = DynamicLibrary.open('kernel32.dll');
    final current = kernel.lookupFunction<IntPtr Function(), int Function()>(
      'GetCurrentProcess',
    );
    final terminate = kernel
        .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>(
          'TerminateProcess',
        );
    terminate(current(), code);
  }
  exit(code);
}
