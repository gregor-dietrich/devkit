package cases;

import lib.Generated;

class AfterTypeParameters {

  <T> @Generated int pick(final T value) {
    return value.hashCode();
  }
}
