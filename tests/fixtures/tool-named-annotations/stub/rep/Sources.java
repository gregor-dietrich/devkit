package rep;

import static java.lang.annotation.RetentionPolicy.SOURCE;

import java.lang.annotation.Repeatable;
import java.lang.annotation.Retention;

/** Stub of a repeatable annotation and a container named NullUnmarked, both of SOURCE retention. */
public final class Sources {
  private Sources() { }

  @Retention(SOURCE)
  @Repeatable(NullUnmarked.class)
  public @interface Unmark {
  }

  @Retention(SOURCE)
  public @interface NullUnmarked {
    Unmark[] value();
  }
}
