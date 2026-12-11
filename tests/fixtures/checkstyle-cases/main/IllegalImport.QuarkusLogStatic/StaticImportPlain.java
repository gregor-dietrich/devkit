package cases;

import static io.quarkus.logging.Log.info;

class StaticImportPlain {

  void run(final int n) {
    info("a" + n);
  }
}
