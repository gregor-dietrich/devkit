package cases;

import io.quarkus.logging.Log;

class LogTypeArgumentCall {

  void run(final long n) {
    Log.<Object>infof("Imported %d rows", n);
  }
}
