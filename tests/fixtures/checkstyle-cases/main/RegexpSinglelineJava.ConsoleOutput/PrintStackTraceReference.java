package cases;

import java.util.List;

class PrintStackTraceReference {

  void run(final List<Exception> errors) {
    errors.forEach(Exception::printStackTrace);
  }
}
