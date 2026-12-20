package cases;

import io.quarkus.test.InjectMock;
import org.junit.jupiter.api.BeforeEach;
import org.mockito.Mock;

class TestAnnotationsAllowed {

  @Mock
  Object mocked;

  @InjectMock
  Object injected;

  @BeforeEach
  void setUp() {}
}
