package cases;

import java.io.PrintWriter;
import java.util.Collections;
import java.util.List;
import java.util.Objects;
import java.util.function.Consumer;
import org.jboss.logging.Logger;

class ExplicitTypeArguments {

  private static final Logger LOG = Logger.getLogger(ExplicitTypeArguments.class);

  List<String> empty() {
    return Collections.<String>emptyList();
  }

  void wrapped(final List<String> lines, final PrintWriter writer) {
    lines.stream().map(Util::<String>wrap).forEach(e -> printStackTrace(writer));
  }

  void argument() {
    run(Objects::<PrintWriter>requireNonNull, w -> printStackTrace(w));
  }

  Consumer<PrintWriter> choice(final boolean flag) {
    return flag ? Objects::<PrintWriter>requireNonNull : w -> printStackTrace(w);
  }

  void validLogTemplate(final long n) {
    LOG.<Object>infof("Imported %s rows", n);
  }

  void lambdaAfterLog() {
    run(LOG.<Object>isTraceEnabled(), w -> infof("a" + w));
  }

  void commentBeforeComparison(final int a, final String y) {
    // LOG.<x
    foo(a > infof("a" + y));
  }
}
