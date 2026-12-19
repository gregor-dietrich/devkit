package core;

/** Rule: an annotation interface the project declares (its elements are never reported either). */
public @interface Project {
  String value();

  int size() default 1;
}
