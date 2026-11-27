package cases;

import java.util.function.Function;

class LambdaBody {

  Function<Integer, Integer> run() {
    return x -> {
      int y = x + 1;
      return y;
    };
  }
}
