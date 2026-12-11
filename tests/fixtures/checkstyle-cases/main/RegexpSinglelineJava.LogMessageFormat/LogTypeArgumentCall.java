package cases;

import io.quarkus.logging.Log;

class LogTypeArgumentCall {

  void run(final String x) {
    Log.<Object>infov("{0}", x);
  }
}
