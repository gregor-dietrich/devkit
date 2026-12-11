package cases;

import java.time.LocalDate;

class TypeArgumentCall {

  LocalDate current() {
    return LocalDate.<Object>now();
  }
}
