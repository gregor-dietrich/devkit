package cases;

import org.jboss.logging.Logger;

class TestTemplateMessage {

  private static final Logger LOG = Logger.getLogger(TestTemplateMessage.class);

  void run(final String id, final Exception e) {
    LOG.infof("Import of %s", id);
  }
}
