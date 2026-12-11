package cases;

import java.time.LocalDateTime;
import java.util.function.Supplier;

class TypeArgumentReference {

  Supplier<LocalDateTime> current() {
    return LocalDateTime::<Object>now;
  }
}
