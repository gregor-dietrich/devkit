package cases;

import java.util.function.Supplier;

class QualifiedReference {

  Supplier<Object> current() {
    return java.time.ZonedDateTime::now;
  }
}
