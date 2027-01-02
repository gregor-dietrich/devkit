package cases;

import java.time.YearMonth;
import java.util.function.Supplier;

class YearMonthReference {

  Supplier<YearMonth> current() {
    return YearMonth::now;
  }
}
