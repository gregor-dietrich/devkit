package cases;

class Constructors {

  Constructors() {}

  static class Nested {

    Nested(final int x) {}
  }

  enum Kind {
    A;

    Kind() {}
  }

  record Explicit(int x) {

    Explicit(final int x) {
      this.x = x;
    }
  }

  record Compact(int x) {

    Compact {
      if (x < 0) {
        throw new IllegalArgumentException();
      }
    }
  }
}
