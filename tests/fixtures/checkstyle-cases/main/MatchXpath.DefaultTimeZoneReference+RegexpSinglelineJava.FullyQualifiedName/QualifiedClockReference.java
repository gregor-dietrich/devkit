package cases;

import java.util.function.Supplier;

class QualifiedClockReference {

  Supplier<Object> current() {
    return java.time.Clock::systemDefaultZone;
  }
}
