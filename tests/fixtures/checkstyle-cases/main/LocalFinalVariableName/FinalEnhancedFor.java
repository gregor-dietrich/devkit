package cases;

import java.util.List;

class FinalEnhancedFor {

  int run(final List<String> items) {
    int total = 0;
    for (final String Bad_item : items) {
      total += Bad_item.length();
    }
    return total;
  }
}
