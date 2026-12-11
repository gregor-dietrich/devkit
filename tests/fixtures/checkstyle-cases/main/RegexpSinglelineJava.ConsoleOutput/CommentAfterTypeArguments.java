package cases;

class CommentAfterTypeArguments {

  void report() {
    run(Util::<String>id /* checked */, System.err::println, Throwable::<Object>printStackTrace);
  }
}
