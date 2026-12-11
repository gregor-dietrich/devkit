package cases;

import static io.quarkus/* c */.logging.Log.infof;

class CommentInStaticImport {

  void run(final int n) {
    infof("x %s", n);
  }
}
