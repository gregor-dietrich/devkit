package cases;

import org.jboss.logging.Logger;

class LogMethodWithLongerName {

  private static final Logger LOG = Logger.getLogger(LogMethodWithLongerName.class);

  void run(final String id) {
    LOG.infoverbose("Import of %s", id);
  }
}
