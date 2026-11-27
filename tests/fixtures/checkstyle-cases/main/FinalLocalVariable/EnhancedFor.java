package cases;

import java.util.List;

class EnhancedFor {

  int run(final List<String> items) {
    int n = 0;
    for (String item : items) {
      n += item.length();
    }
    return n;
  }
}
