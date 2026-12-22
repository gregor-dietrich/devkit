package u;

import org.jspecify.annotations.NullMarked;

/** Listed: a mark on a constructor or a method does not cover the class. */
public class OnMethod {
  @NullMarked
  OnMethod() {
  }

  @NullMarked
  void method() {
  }
}
