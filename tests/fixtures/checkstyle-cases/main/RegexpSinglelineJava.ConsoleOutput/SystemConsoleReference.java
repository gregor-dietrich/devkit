package cases;

import java.util.function.Supplier;

class SystemConsoleReference {

  void run(final String id) {
    final Supplier<?> console = System::console;
    console.get();
  }
}
