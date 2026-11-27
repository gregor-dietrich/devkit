package cases;

record RecordComponents(String id, int n) {

  RecordComponents {
    id = id.trim();
  }
}
