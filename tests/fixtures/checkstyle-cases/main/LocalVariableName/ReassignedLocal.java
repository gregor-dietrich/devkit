package cases;

class ReassignedLocal {

  int run() {
    int bad_name = 1;
    bad_name++;
    return bad_name;
  }
}
