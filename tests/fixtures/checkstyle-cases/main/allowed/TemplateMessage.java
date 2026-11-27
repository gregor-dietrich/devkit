package cases;

import org.jboss.logging.Logger;

class TemplateMessage {

  private static final Logger LOG = Logger.getLogger(TemplateMessage.class);

  void run(final String id, final Exception e) {
    LOG.infof("Import of %s", id);
  }
}
