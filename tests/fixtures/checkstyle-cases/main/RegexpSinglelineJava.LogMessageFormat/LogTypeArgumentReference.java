package cases;

import java.util.List;
import org.jboss.logging.Logger;

class LogTypeArgumentReference {

  private static final Logger LOG = Logger.getLogger(LogTypeArgumentReference.class);

  void run(final List<String> values) {
    values.forEach(LOG::<Object>infov);
  }
}
