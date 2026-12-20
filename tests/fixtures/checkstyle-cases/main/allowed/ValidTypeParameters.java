package cases;

class ValidTypeParameters<T, T1, RequestT> {

  record Item<ItemT>(ItemT value) {}

  interface Pair<KeyT, ValueT> {}

  static <ValueT> ValueT identity(final ValueT value) {
    return value;
  }
}
