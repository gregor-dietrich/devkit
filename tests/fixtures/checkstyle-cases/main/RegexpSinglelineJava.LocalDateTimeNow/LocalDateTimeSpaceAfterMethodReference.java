package cases;

import java.time.LocalDateTime;
import java.util.function.Supplier;

class LocalDateTimeSpaceAfterMethodReference {

  Supplier<LocalDateTime> current() {
    return LocalDateTime:: now;
  }
}
