package cases;

import java.time.chrono.MinguoDate;
import java.util.function.Supplier;

class MinguoDateReference {

  Supplier<MinguoDate> current() {
    return MinguoDate::now;
  }
}
