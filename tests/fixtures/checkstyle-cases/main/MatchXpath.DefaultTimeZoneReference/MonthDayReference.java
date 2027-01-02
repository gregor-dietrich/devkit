package cases;

import java.time.MonthDay;
import java.util.function.Supplier;

class MonthDayReference {

  Supplier<MonthDay> current() {
    return MonthDay::now;
  }
}
