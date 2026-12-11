package cases;

import java.util.List;

class PrintStackTraceTypeArgumentReference {

  void run(final List<Exception> errors) {
    errors.forEach(Throwable::<Object>printStackTrace);
  }
}
