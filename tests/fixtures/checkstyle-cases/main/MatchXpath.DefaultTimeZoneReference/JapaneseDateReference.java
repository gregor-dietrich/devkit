package cases;

import java.time.chrono.JapaneseDate;
import java.util.function.Supplier;

class JapaneseDateReference {

  Supplier<JapaneseDate> current() {
    return JapaneseDate::now;
  }
}
