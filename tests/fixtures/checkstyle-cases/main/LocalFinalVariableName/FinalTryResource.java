package cases;

import java.io.IOException;
import java.io.StringReader;

class FinalTryResource {

  int run() throws IOException {
    try (final StringReader Bad_reader = new StringReader("x")) {
      return Bad_reader.read();
    }
  }
}
