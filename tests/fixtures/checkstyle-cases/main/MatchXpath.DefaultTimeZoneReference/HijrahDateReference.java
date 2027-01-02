package cases;

import java.time.chrono.HijrahDate;
import java.util.function.Supplier;

class HijrahDateReference {

  Supplier<HijrahDate> current() {
    return HijrahDate::now;
  }
}
