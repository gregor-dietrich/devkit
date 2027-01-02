package cases;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.function.Supplier;

class ZonedReferences {

  Supplier<ZonedDateTime> zoned(final ZoneId zone) {
    return () -> ZonedDateTime.now(zone);
  }

  Supplier<Clock> utc() {
    return Clock::systemUTC;
  }

  Supplier<Instant> instant() {
    return Instant::now;
  }

  Supplier<Object> own() {
    return ZonedReferences::now;
  }

  static Object now() {
    return "now";
  }
}
