package other;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

/** An annotation that shares only its simple name with JSpecify's. */
@Retention(RetentionPolicy.RUNTIME)
public @interface NullMarked {
}
