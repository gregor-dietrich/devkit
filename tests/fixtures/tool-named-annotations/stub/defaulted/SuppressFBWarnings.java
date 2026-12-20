package defaulted;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

/** Stub of a library annotation named SuppressFBWarnings of another package: its value has a default and a second element. */
@Retention(RetentionPolicy.CLASS)
public @interface SuppressFBWarnings {
  String value() default "";
  String justification() default "";
}
