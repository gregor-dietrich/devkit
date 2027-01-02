package cases;

import java.time.OffsetTime;
import java.util.function.Supplier;

class CommentInReference {

  Supplier<OffsetTime> current() {
    return OffsetTime::/* zone */ now;
  }
}
