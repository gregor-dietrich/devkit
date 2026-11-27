package cases;

import java.util.List;

class FinalEverywhere {

  private final int value;

  FinalEverywhere(final int n) {
    this.value = n;
  }

  int run(final List<String> items) {
    final int count = items.size();
    try {
      for (final String item : items) {
        return item.length() + count;
      }
      return value;
    } catch (final RuntimeException e) {
      throw e;
    }
  }
}
