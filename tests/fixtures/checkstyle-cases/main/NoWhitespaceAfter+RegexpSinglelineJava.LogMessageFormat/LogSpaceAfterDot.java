package cases;

import org.jboss.logging.Logger;

class LogSpaceAfterDot {

  private static final Logger LOG = Logger.getLogger(LogSpaceAfterDot.class);

  void run(final String id) {
    LOG. infov("Import of {0}", id);
  }
}
