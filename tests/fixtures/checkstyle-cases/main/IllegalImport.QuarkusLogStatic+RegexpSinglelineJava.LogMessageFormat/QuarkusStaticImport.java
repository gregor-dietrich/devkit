package cases;

import static io.quarkus.logging.Log.infov;

class QuarkusStaticImport {

  void run(final String x) {
    infov("value {0}", x);
  }
}
