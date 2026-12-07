package cases;

class SuppressWarningsValuePair {

  @SuppressWarnings(value = "unchecked")
  int first;

  @SuppressWarnings(value = {"unchecked", "rawtypes"})
  int second;
}
