package cases;

import java.util.List;
import org.jboss.logging.Logger;

class NestedTypeArgumentCall {

  private static final Logger LOG = Logger.getLogger(NestedTypeArgumentCall.class);

  void run(final String x) {
    LOG.<List<String>>infof("a" + x);
  }
}
