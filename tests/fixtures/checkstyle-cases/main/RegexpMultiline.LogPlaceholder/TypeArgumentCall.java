package cases;

import org.jboss.logging.Logger;

class TypeArgumentCall {

  private static final Logger LOG = Logger.getLogger(TypeArgumentCall.class);

  void run(final long n) {
    LOG.<Object>infof("%d", n);
  }
}
