package cases;

import java.util.function.BiConsumer;
import org.jboss.logging.Logger;

class LogMethodReference {

  private static final Logger LOG = Logger.getLogger(LogMethodReference.class);

  BiConsumer<String, Object> sink() {
    return LOG::infov;
  }
}
