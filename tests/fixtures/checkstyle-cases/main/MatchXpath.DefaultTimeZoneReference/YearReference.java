package cases;

import java.time.Year;
import java.util.function.Supplier;

class YearReference {

  Supplier<Year> current() {
    return Year::now;
  }
}
