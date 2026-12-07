package cases;

import java.time.LocalDate;
import java.util.function.Supplier;

class LocalDateSpaceAfterMethodReference {

  Supplier<LocalDate> current() {
    return LocalDate:: now;
  }
}
