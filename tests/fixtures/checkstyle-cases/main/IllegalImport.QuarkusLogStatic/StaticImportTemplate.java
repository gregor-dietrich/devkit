package cases;

import static io.quarkus.logging.Log.infof;

class StaticImportTemplate {

  void run(final int n) {
    infof("Imported %d rows", n);
    infof("Imported " + n + " rows");
  }
}
