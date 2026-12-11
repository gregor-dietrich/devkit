package cases;

class AnonymousMethodNamedLikeType {

  void run() {
    new Object() {
      void Object() {}
    };
  }
}
