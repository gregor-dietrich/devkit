package cases;

import java.util.List;

class ForInitializer {

  int run(final List<String> items) {
    int total = 0;
    for (int i = 0, n = items.size(); i < n; i++) {
      total += i;
    }
    return total;
  }
}
