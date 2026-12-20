package dep;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

/** Stub of a library annotation with Generated in its name that is no container. */
@Retention(RetentionPolicy.RUNTIME)
public @interface GeneratedValue {
  String strategy() default "";
}
