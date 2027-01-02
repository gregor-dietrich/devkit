package cases;

import io.quarkus.logging.Log;

class QuarkusLog {

  void run(final long n, final Exception e) {
    Log.infof("Imported %d rows", n);
  }
}
