package cases;

class AnnotatedAnonymousNew {

  Object create() {
    return new javax.annotation.processing.@Marks.Note AbstractProcessor() {};
  }
}
