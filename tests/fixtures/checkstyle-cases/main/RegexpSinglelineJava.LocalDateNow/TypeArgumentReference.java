package cases;

import java.time.LocalDate;
import java.util.function.Supplier;

class TypeArgumentReference {

  Supplier<LocalDate> current() {
    return LocalDate::<Object>now;
  }
}
