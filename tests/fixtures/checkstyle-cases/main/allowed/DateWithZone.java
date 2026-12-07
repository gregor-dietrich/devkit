package cases;

import java.time.Clock;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.function.Supplier;

class DateWithZone {

  LocalDate today() {
    return LocalDate.now(ZoneId.systemDefault());
  }

  LocalDateTime current(final Clock clock) {
    return LocalDateTime.now(clock);
  }

  Supplier<Object> later() {
    return LocalDate::nowOrLater;
  }

  Supplier<Object> laterStill() {
    return LocalDateTime::nowOrLater;
  }
}
