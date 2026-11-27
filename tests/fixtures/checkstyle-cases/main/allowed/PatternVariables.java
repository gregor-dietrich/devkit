package cases;

class PatternVariables {

  record Pair(String first, String second) {}

  int run(final Object o) {
    if (o instanceof String f) {
      return f.length();
    }
    if (o instanceof Pair(String first, String second)) {
      return first.length() + second.length();
    }
    return switch (o) {
      case Integer i -> i;
      default -> 0;
    };
  }
}
