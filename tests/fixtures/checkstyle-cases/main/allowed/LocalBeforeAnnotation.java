package cases;

class LocalBeforeAnnotation {

  @interface Before {}

  @Before
  void run() {}
}
