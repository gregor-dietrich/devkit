package rep;

import static java.lang.annotation.RetentionPolicy.RUNTIME;

import java.lang.annotation.Retention;

/** Stub of an annotation named NullUnmarked whose array of annotations is not the element value. */
public final class Odd {
  private Odd() { }

  @Retention(RUNTIME)
  public @interface NullUnmarked {
    Repeatables.Plain[] items();
  }
}
