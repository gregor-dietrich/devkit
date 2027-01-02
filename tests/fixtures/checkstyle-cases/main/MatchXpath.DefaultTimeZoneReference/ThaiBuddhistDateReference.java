package cases;

import java.time.chrono.ThaiBuddhistDate;
import java.util.function.Supplier;

class ThaiBuddhistDateReference {

  Supplier<ThaiBuddhistDate> current() {
    return ThaiBuddhistDate::now;
  }
}
