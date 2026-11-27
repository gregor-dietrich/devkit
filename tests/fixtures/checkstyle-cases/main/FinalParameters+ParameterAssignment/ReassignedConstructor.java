package cases;

class ReassignedConstructor {

  private final int value;

  ReassignedConstructor(int n) {
    n = 1;
    this.value = n;
  }
}
