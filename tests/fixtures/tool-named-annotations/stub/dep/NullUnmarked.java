package dep;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

/** Stub of a library annotation named like NullAway's that is no container: its value holds strings. */
@Retention(RetentionPolicy.CLASS)
public @interface NullUnmarked {
  String[] value() default {};
}
