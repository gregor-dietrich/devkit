package cases;

import java.io.IOException;
import java.io.StringReader;

class TryWithResources {

  int run() throws IOException {
    try (StringReader reader = new StringReader("x")) {
      return reader.read();
    }
  }
}
