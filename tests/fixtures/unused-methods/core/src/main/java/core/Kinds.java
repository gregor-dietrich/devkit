package core;

/** Rules: enum, record, annotation interface and main methods, a nested class. */
public class Kinds {
  /** Not reported: the entry point. */
  public static void main(final String[] args) {
  }

  /** Not reported: an instance main without parameters. */
  public void main() {
  }

  /** Reported: not a main method. */
  public static void main(final int count) {
  }

  /** Rule: values() and valueOf(String) are not reported; unusedLabel is. */
  public enum Color {
    RED;

    public String unusedLabel() {
      return "";
    }
  }

  /** Rule: x() and y() are component accessors; the others are reported. */
  public record Point(int x, int y) {
    public int x(final int scale) {
      return x * scale;
    }

    public double distance() {
      return Math.hypot(x, y);
    }
  }

  /** Rule: the elements are never reported. */
  public @interface Option {
    String name();

    int size() default 1;
  }

  /** Rule: a nested class is named by its binary name. */
  public static class Inner {
    public void deep() {
    }
  }
}
