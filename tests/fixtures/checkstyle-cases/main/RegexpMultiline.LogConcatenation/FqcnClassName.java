package cases;

import org.jboss.logging.Logger;
import org.jboss.logging.Logger.Level;

class FqcnClassName {

  private static final Logger LOG = Logger.getLogger(FqcnClassName.class);

  void run(final Level level, final String name, final Throwable e) {
    LOG.logf(FqcnClassName.class.getName(), level, e, String.format("x %s", name));
  }
}
