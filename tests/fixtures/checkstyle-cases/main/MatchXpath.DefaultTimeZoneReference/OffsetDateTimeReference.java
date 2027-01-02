package cases;

import java.time.OffsetDateTime;
import java.util.function.Supplier;

class OffsetDateTimeReference {

  Supplier<OffsetDateTime> current() {
    return OffsetDateTime::now;
  }
}
