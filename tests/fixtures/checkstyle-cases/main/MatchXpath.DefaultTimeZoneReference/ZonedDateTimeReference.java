package cases;

import java.time.ZonedDateTime;
import java.util.function.Supplier;

class ZonedDateTimeReference {

  Supplier<ZonedDateTime> current() {
    return ZonedDateTime::now;
  }
}
