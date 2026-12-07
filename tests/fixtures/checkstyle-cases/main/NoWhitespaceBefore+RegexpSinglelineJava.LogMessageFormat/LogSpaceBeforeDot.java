package cases;

import org.jboss.logging.Logger;

class LogSpaceBeforeDot {

  private static final Logger LOG = Logger.getLogger(LogSpaceBeforeDot.class);

  void run(final String id) {
    LOG .infov("Import of {0}", id);
  }
}
