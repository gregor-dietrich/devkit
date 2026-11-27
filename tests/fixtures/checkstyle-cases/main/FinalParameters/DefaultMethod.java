package cases;

interface DefaultMethod {

  default int run(String id) {
    return id.length();
  }
}
