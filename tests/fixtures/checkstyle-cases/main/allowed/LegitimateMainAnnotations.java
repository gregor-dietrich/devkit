package cases;

import jakarta.annotation.PostConstruct;
import jakarta.inject.Inject;
import javax.annotation.processing.SupportedSourceVersion;
import javax.lang.model.SourceVersion;
import org.springframework.beans.factory.annotation.Autowired;

class LegitimateMainAnnotations {

  @Inject
  Object injected;

  @Autowired
  Object wired;

  @PostConstruct
  void init() {}

  @SupportedSourceVersion(SourceVersion.RELEASE_21)
  static class Helper {}
}
