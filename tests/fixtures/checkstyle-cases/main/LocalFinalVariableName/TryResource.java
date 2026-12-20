package cases;

import java.io.IOException;
import java.io.StringReader;

class TryResource {

  int run() throws IOException {
    try (StringReader Bad_reader = new StringReader("x")) {
      return Bad_reader.read();
    }
  }
}
