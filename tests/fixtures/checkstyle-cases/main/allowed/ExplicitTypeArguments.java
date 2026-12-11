package cases;

import java.io.PrintWriter;
import java.util.Collections;
import java.util.List;
import java.util.Objects;
import java.util.function.Consumer;

class ExplicitTypeArguments {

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
}
