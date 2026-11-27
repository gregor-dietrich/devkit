package cases;

import io.quarkus.logging.Log;

class QuarkusLog {

  void run(final String x) {
    Log.infof("value " + x);
  }
}
