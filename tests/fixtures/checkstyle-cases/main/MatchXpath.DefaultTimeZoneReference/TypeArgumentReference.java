package cases;

import java.time.ZonedDateTime;
import java.util.function.Supplier;

class TypeArgumentReference {

  Supplier<ZonedDateTime> current() {
    return ZonedDateTime::<Object>now;
  }
}
