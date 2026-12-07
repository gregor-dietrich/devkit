package cases;

import java.time.LocalDateTime;
import java.util.function.Supplier;

class LocalDateTimeMethodReference {

  Supplier<LocalDateTime> current() {
    return LocalDateTime::now;
  }
}
