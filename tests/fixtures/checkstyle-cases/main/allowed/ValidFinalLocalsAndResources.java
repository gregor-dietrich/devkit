package cases;

import java.io.IOException;
import java.io.StringReader;
import java.util.List;

class ValidFinalLocalsAndResources {

  int run(final List<String> items) throws IOException {
    final int value = 1;
    final int _ = 2;
    int total = value;
    for (final String _ : items) {
      total++;
    }
    try (var reader = new StringReader("x");
        final var other = new StringReader("y")) {
      total += reader.read() + other.read();
    }
    final StringReader existing = new StringReader("z");
    try (existing) {
      total += existing.read();
    }
    return total;
  }
}
