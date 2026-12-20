package cases;

class CommentInQualifiedAnnotation {

  @org.junit./* x */Before
  void run() {}
}
