package cases;

import java.time.LocalDateTime;

class TypeArgumentCall {

  LocalDateTime current() {
    return LocalDateTime.<Object>now();
  }
}
