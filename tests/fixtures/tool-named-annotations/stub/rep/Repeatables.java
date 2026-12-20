package rep;

import static java.lang.annotation.ElementType.CONSTRUCTOR;
import static java.lang.annotation.ElementType.FIELD;
import static java.lang.annotation.ElementType.METHOD;
import static java.lang.annotation.ElementType.PACKAGE;
import static java.lang.annotation.ElementType.PARAMETER;
import static java.lang.annotation.ElementType.RECORD_COMPONENT;
import static java.lang.annotation.ElementType.TYPE;
import static java.lang.annotation.RetentionPolicy.CLASS;
import static java.lang.annotation.RetentionPolicy.RUNTIME;

import java.lang.annotation.Repeatable;
import java.lang.annotation.Retention;
import java.lang.annotation.Target;

/**
 * Stubs of library annotations that are repeatable. Used twice on one place, each is written as its container, whose
 * name is what a tool reads. The retention of a repeatable and its container is the same.
 */
public final class Repeatables {
  private Repeatables() { }

  @Retention(RUNTIME)
  @Repeatable(BulkSuppressWarnings.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Bulk {
    String value() default "";
  }

  @Retention(RUNTIME)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface BulkSuppressWarnings {
    Bulk[] value();
  }

  @Retention(CLASS)
  @Repeatable(BulkSuppressFBWarnings.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Fb {
    String value() default "";
  }

  @Retention(CLASS)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface BulkSuppressFBWarnings {
    Fb[] value();
  }

  @Retention(RUNTIME)
  @Repeatable(NullUnmarked.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Unmark {
    String value() default "";
  }

  @Retention(RUNTIME)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface NullUnmarked {
    Unmark[] value();
  }

  @Retention(CLASS)
  @Repeatable(Initializer.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Init {
    String value() default "";
  }

  @Retention(CLASS)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Initializer {
    Init[] value();
  }

  @Retention(RUNTIME)
  @Repeatable(CoverageGenerated.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Cov {
    String value() default "";
  }

  @Retention(RUNTIME)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface CoverageGenerated {
    Cov[] value();
  }

  @Retention(CLASS)
  @Repeatable(Plains.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Plain {
    String value() default "";
  }

  @Retention(CLASS)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Plains {
    Plain[] value();
  }

  /** On a record component only, so that javac copies it to no field, accessor or parameter. */
  @Retention(CLASS)
  @Repeatable(CompSuppressWarnings.class)
  @Target(RECORD_COMPONENT)
  public @interface Comp {
    String value() default "";
  }

  @Retention(CLASS)
  @Target(RECORD_COMPONENT)
  public @interface CompSuppressWarnings {
    Comp[] value();
  }

  @Retention(RUNTIME)
  @Repeatable(GeneratedBy.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Gen {
    String value() default "";
  }

  /** Generated is at the start of its name, not at the end as in CoverageGenerated. */
  @Retention(RUNTIME)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface GeneratedBy {
    Gen[] value();
  }

  /** The name has SuppressWarnings in the middle only. */
  @Retention(RUNTIME)
  @Repeatable(SuppressWarningsLog.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface Lg {
    String value() default "";
  }

  @Retention(RUNTIME)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface SuppressWarningsLog {
    Lg[] value();
  }

  /** The name ends in NullUnmarked, which no tool reads. */
  @Retention(RUNTIME)
  @Repeatable(MyNullUnmarked.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface MyUn {
    String value() default "";
  }

  @Retention(RUNTIME)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface MyNullUnmarked {
    MyUn[] value();
  }

  /** The name ends in Initializer, which no tool reads. */
  @Retention(CLASS)
  @Repeatable(MyInitializer.class)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface MyIn {
    String value() default "";
  }

  @Retention(CLASS)
  @Target({TYPE, FIELD, METHOD, CONSTRUCTOR, PARAMETER, PACKAGE})
  public @interface MyInitializer {
    MyIn[] value();
  }

  /** A container with Generated in its name, on a record component only. */
  @Retention(CLASS)
  @Repeatable(CompGenerated.class)
  @Target(RECORD_COMPONENT)
  public @interface CompGen {
    String value() default "";
  }

  @Retention(CLASS)
  @Target(RECORD_COMPONENT)
  public @interface CompGenerated {
    CompGen[] value();
  }
}
