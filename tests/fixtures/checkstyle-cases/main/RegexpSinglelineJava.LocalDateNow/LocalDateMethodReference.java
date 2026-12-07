package cases;

import java.time.LocalDate;
import java.util.function.Supplier;

class LocalDateMethodReference {

  Supplier<LocalDate> current() {
    return LocalDate::now;
  }
}
