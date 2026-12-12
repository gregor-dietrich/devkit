package cases;

import org.jboss.logging.Logger;

class WrappedTypeArgumentCall {

  private static final Logger LOG = Logger.getLogger(WrappedTypeArgumentCall.class);

  void run(final String x) {
    LOG.<Object>
        infof("a" + x);
  }
}
