package cases;

import org.jboss.logging.Logger;

class AnnotatedTypeArgumentCall {

  private static final Logger LOG = Logger.getLogger(AnnotatedTypeArgumentCall.class);

  void run(final long n) {
    LOG.<@Size(max = 1) Object>infof("%d", n);
  }
}
