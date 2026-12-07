package cases;

import java.util.function.Supplier;

class OwnLocalDate {

  OwnLocalDate today() {
    return OwnLocalDate.now();
  }

  Supplier<Object> later() {
    return OwnLocalDateTime::now;
  }
}
