package cases;

import java.time.Clock;
import java.util.function.Supplier;

class SystemDefaultZoneReference {

  Supplier<Clock> current() {
    return Clock::systemDefaultZone;
  }
}
