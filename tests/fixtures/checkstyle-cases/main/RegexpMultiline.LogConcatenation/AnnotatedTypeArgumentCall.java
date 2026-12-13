package cases;

import org.jboss.logging.Logger;

class AnnotatedTypeArgumentCall {

  private static final Logger LOG = Logger.getLogger(AnnotatedTypeArgumentCall.class);

  void run(final String x) {
    LOG.<@Size(max = 1) Object>infof("a" + x);
  }
}
