package dep;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

/** Stub of a library class that declares a member annotation named SuppressWarnings, which its subclasses inherit. */
public class Base {
  /** RUNTIME retention. */
  @Retention(RetentionPolicy.RUNTIME)
  public @interface SuppressWarnings {
    String[] value() default {};
  }
}
