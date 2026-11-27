package cases;

import java.util.function.Function;

class AnonymousClassMethod {

  Function<String, Integer> run() {
    return new Function<>() {
      @Override
      public Integer apply(String id) {
        return id.length();
      }
    };
  }
}
