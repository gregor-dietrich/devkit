package cases;

import java.time.LocalTime;
import java.util.function.Supplier;

class LocalTimeReference {

  Supplier<LocalTime> current() {
    return LocalTime::now;
  }
}
