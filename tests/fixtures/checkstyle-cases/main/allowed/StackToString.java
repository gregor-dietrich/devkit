package cases;

import java.io.PrintWriter;
import java.io.StringWriter;

class StackToString {

  String render(final Exception e) {
    final var sw = new StringWriter();
    e.printStackTrace(new PrintWriter(sw));
    return sw.toString();
  }
}
