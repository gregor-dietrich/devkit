package dep;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

/** Stub of a library interface that declares a member annotation named SuppressWarnings, which implementers inherit. */
public interface Api {
  /** CLASS retention. */
  @Retention(RetentionPolicy.CLASS)
  @interface SuppressWarnings {
    String[] value() default {};
  }
}
