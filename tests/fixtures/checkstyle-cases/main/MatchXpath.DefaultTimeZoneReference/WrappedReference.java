package cases;

import java.time.ZonedDateTime;
import java.util.function.Supplier;

class WrappedReference {

  Supplier<ZonedDateTime> current() {
    return ZonedDateTime
        ::now;
  }
}
