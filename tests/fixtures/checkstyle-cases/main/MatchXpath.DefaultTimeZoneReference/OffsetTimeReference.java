package cases;

import java.time.OffsetTime;
import java.util.function.Supplier;

class OffsetTimeReference {

  Supplier<OffsetTime> current() {
    return OffsetTime::now;
  }
}
