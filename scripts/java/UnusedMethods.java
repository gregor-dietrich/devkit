// Lists the non-private methods of a Maven project's production classes that no production code calls.
//
// Usage: java UnusedMethods.java MODULE_DIR...   (absolute module directories; JDK 24 or later)
//
// Per module it reads target/classes, target/devkit/classpath (one line of File.pathSeparator-separated
// entries, empty for none), target/generated-sources, and src/main/java. It only parses bytes
// (java.lang.classfile) and never loads a project class. It prints one method per line on stdout, sorted, in
// UTF-8: pkg.Class$Nested#method(java.lang.String,int[]), the binary class name and the erased parameter
// types. Exit 0 with or without findings; a module without classes contributes nothing, and no class at all
// prints nothing. A problem (a missing or unusable classpath file or entry, a class file that cannot be
// read, a class (not only module-info) under target/classes/META-INF/versions, an unresolvable supertype, a
// class in two modules) prints "ERROR: ..." on stderr, nothing on stdout, and exits 1. A classpath entry
// that does not exist is accepted when it is a listed module's target/classes.
//
// A method is unused when it is no entry point and no reachable method calls it. Never reported:
// private, synthetic and bridge methods, constructors, static initialisers, main, enum values/valueOf,
// record component accessors, annotation elements, methods of generated classes, overrides (directly or
// through a bridge; a package-private method only when the overriding class is in its package), a superclass
// method that a project subclass inherits as the implementation of an interface method. A class is
// generated when its SourceFile names a .java file under the module's target/generated-sources (any trailing
// path of it) and the module has no src/main/java/<package path><SourceFile>. Entry points, which start the
// reachability whatever their visibility: methods with a declaration annotation that counts, with an
// @Observes, @ObservesAsync or @Disposes parameter (unless the project declares that annotation), and
// accessors (get, is, set, not static) of a field with an annotation that counts. An annotation counts
// unless it is in java.lang, is a project annotation, or is named Nullable, Nonnull, NonNull,
// SuppressFBWarnings, JsonIgnore or Transactional (for a field, also Inject and ConfigProperty). Calls are
// invoke instructions and method handles, resolved up the hierarchy to the declaring project method; a
// call also counts for the project methods that method overrides, and for the inherited project
// declarations of the same name and parameters. Every other non-private method that is never reported
// (constructors, static initialisers, overrides, bridges, methods of generated classes) starts the
// reachability too. Private methods and lambda bodies start nothing: they count once something reachable
// calls them. A type named by a project class resolves in a project class, then the running JDK, then the
// jars of that class's module, then those of the other modules in argument order.
//
// Rejected alternatives. ArchUnit: two jars devkit has no way to fetch and verify, and a wait for ArchUnit at
// each new JDK. A Maven plugin: devkit would have to publish one; a test class per project: a copy of the
// rule in each. A list of entry-point annotations per framework: every missing annotation is a false finding
// in every project, so any library annotation counts, except the short neutral list. A baseline file of old
// findings: old methods stay with no reason recorded.

import java.io.File;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.lang.classfile.Annotation;
import java.lang.classfile.AttributedElement;
import java.lang.classfile.Attributes;
import java.lang.classfile.ClassFile;
import java.lang.classfile.ClassModel;
import java.lang.classfile.MethodModel;
import java.lang.classfile.instruction.ConstantInstruction;
import java.lang.classfile.instruction.InvokeDynamicInstruction;
import java.lang.classfile.instruction.InvokeInstruction;
import java.lang.constant.ClassDesc;
import java.lang.constant.DirectMethodHandleDesc;
import java.lang.constant.DynamicConstantDesc;
import java.lang.constant.MethodTypeDesc;
import java.lang.invoke.MethodHandleInfo;
import java.lang.module.ModuleFinder;
import java.lang.module.ModuleReference;
import java.lang.reflect.AccessFlag;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.InvalidPathException;
import java.nio.file.Path;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;
import java.util.jar.JarFile;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import java.util.zip.ZipFile;

public final class UnusedMethods implements AutoCloseable {
  private static final Set<String> NEUTRAL = Set.of("Nullable", "Nonnull", "NonNull", "SuppressFBWarnings",
      "JsonIgnore", "Transactional");
  /** On a field, neutral too. */
  private static final Set<String> INJECTION = Set.of("Inject", "ConfigProperty");
  private static final Set<String> PARAMETER_ENTRIES = Set.of("jakarta/enterprise/event/Observes",
      "jakarta/enterprise/event/ObservesAsync", "jakarta/enterprise/inject/Disposes");
  private static final Pattern ACCESSOR = Pattern.compile("(get|is|set)(.+)");

  /** A method, or a call to one, by internal owner name, name and descriptor. */
  private record Ref(String owner, String name, String desc) {
    String params() {
      return desc.substring(0, desc.indexOf(')') + 1);
    }

    /** What an override keeps: the name and the erased parameters. */
    String signature() {
      return name + params();
    }
  }

  /** An open jar of a classpath and the names of the classes it holds. */
  private record Jar(JarFile file, List<String> classes) { }

  /** A library class: of the running JDK when jar is null, else of that jar. */
  private record Source(Path jar, String name) { }

  /** A problem with the input; reported as one ERROR line, without a stack trace. */
  private static final class Failure extends RuntimeException {
    private static final long serialVersionUID = 1L;

    Failure(final String message) {
      super(message, null, false, false);
    }
  }

  private final List<Path> modules;
  private final Map<String, ClassModel> project = new TreeMap<>();
  private final Map<String, Path> moduleOf = new HashMap<>();
  private final Set<String> generated = new HashSet<>();
  private final Map<String, ModuleReference> jdkPackages = new HashMap<>();
  private final Map<Path, Jar> jars = new HashMap<>();
  /** Per module, the first jar of its classpath that holds each class. */
  private final Map<Path, Map<String, Path>> jarOf = new HashMap<>();
  private final Map<Source, Optional<ClassModel>> library = new HashMap<>();
  private final Map<String, List<ClassModel>> ancestors = new HashMap<>();
  private final Map<Ref, Set<Ref>> calls = new HashMap<>();

  public static void main(final String[] args) throws IOException {
    final List<String> findings;
    try (var program = new UnusedMethods(Stream.of(args).map(Path::of).toList())) {
      findings = program.run();
    } catch (final Failure | IllegalArgumentException e) {
      System.err.println("ERROR: " + e.getMessage());
      System.exit(1);
      return;
    } catch (final UncheckedIOException e) {
      System.err.println("ERROR: " + e.getCause());
      System.exit(1);
      return;
    }
    final var lines = findings.stream().map(line -> line + "\n").collect(Collectors.joining());
    System.out.write(lines.getBytes(StandardCharsets.UTF_8));
    System.out.flush();
  }

  private UnusedMethods(final List<Path> modules) {
    this.modules = modules;
    ModuleFinder.ofSystem().findAll()
        .forEach(ref -> ref.descriptor().packages().forEach(p -> jdkPackages.put(p, ref)));
  }

  @Override
  public void close() throws IOException {
    for (final var jar : jars.values()) {
      jar.file().close();
    }
  }

  private List<String> run() {
    modules.forEach(this::loadClasses);
    modules.forEach(this::loadClasspath);
    project.values().forEach(this::ancestorsOf);
    project.values().forEach(this::readCalls);
    return unused();
  }

  // ---- reading the project and its classpath

  private void loadClasses(final Path module) {
    final var classes = module.resolve("target/classes");
    final var sources = module.resolve("src/main/java");
    final var suffixes = generatedSources(module.resolve("target/generated-sources"));
    try (var files = Files.isDirectory(classes) ? Files.walk(classes) : Stream.<Path>empty()) {
      for (final var file : files.filter(f -> f.toString().endsWith(".class")).sorted().toList()) {
        final var model = parse(Files.readAllBytes(file), file.toString());
        final var name = model.thisClass().asInternalName();
        if (name.equals("module-info") || name.endsWith("package-info")) {
          continue;
        }
        if (classes.relativize(file).startsWith("META-INF/versions")) {
          throw new Failure(file + ": classes of a multi-release module are not supported");
        }
        final var other = moduleOf.putIfAbsent(name, module);
        if (other != null) {
          throw new Failure("class " + dotted(name) + " is in both " + other + " and " + module);
        }
        project.put(name, model);
        model.findAttribute(Attributes.sourceFile()).map(a -> packageOf(name) + a.sourceFile().stringValue())
            .filter(source -> suffixes.contains(source) && !Files.exists(sources.resolve(source)))
            .ifPresent(source -> generated.add(name));
      }
    } catch (final IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  /** Every trailing path of a .java file under dir, so that "pkg/Name.java" finds it whatever the source root. */
  private static Set<String> generatedSources(final Path dir) {
    final var suffixes = new HashSet<String>();
    try (var files = Files.isDirectory(dir) ? Files.walk(dir) : Stream.<Path>empty()) {
      files.filter(f -> f.toString().endsWith(".java")).forEach(f -> {
        final var parts = dir.relativize(f).toString().replace(File.separatorChar, '/').split("/");
        for (var i = 0; i < parts.length; i++) {
          suffixes.add(String.join("/", Arrays.copyOfRange(parts, i, parts.length)));
        }
      });
    } catch (final IOException e) {
      throw new UncheckedIOException(e);
    }
    return suffixes;
  }

  private void loadClasspath(final Path module) {
    final var file = module.resolve("target/devkit/classpath");
    if (!Files.isRegularFile(file)) {
      throw new Failure(module + ": target/devkit/classpath is missing");
    }
    jarOf.put(module, new HashMap<>());
    try {
      final var line = Files.readString(file).strip();
      for (final var entry : line.isEmpty() ? new String[0] : line.split(File.pathSeparator, -1)) {
        final var path = Path.of(entry);
        final var listed = modules.stream().anyMatch(m -> sameFile(m.resolve("target/classes"), path));
        if (Files.isDirectory(path)) {
          if (!listed) {
            throw new Failure(module + ": classpath entry '" + entry
                + "' is a directory other than the target/classes of a module that is read: list its module in MODULES"
                + " (a dependency on a module's test-jar is not supported)");
          }
        } else if (Files.exists(path)) {
          addJar(module, path.toRealPath());
        } else if (!listed) {
          throw new Failure(module + ": classpath entry '" + entry + "' does not exist");
        }
      }
    } catch (final IOException e) {
      throw new UncheckedIOException(e);
    } catch (final InvalidPathException e) {
      throw new Failure(module + ": target/devkit/classpath: " + e.getReason());
    }
  }

  /** Whether both are the same file, or, when one is missing, the same normalized absolute path. */
  private static boolean sameFile(final Path a, final Path b) {
    try {
      return Files.exists(a) && Files.exists(b) ? a.toRealPath().equals(b.toRealPath())
          : a.toAbsolutePath().normalize().equals(b.toAbsolutePath().normalize());
    } catch (final IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  /** A jar is read as a multi-release jar at the running JDK's version; a non-.jar file that is no ZIP holds none. */
  private void addJar(final Path module, final Path path) {
    final var jar = jars.computeIfAbsent(path, this::openJar);
    if (jar != null) {
      jar.classes().forEach(name -> jarOf.get(module).putIfAbsent(name, path));
    }
  }

  private Jar openJar(final Path path) {
    try {
      final var file = new JarFile(path.toFile(), false, ZipFile.OPEN_READ, JarFile.runtimeVersion());
      final var suffix = ".class";
      return new Jar(file, file.versionedStream().map(e -> e.getName()).filter(n -> n.endsWith(suffix))
          .map(n -> n.substring(0, n.length() - suffix.length())).toList());
    } catch (final IOException e) {
      if (path.toString().endsWith(".jar")) {
        throw new Failure(path + " cannot be read as a ZIP: " + e.getMessage());
      }
      return null;
    }
  }

  /** java.lang.classfile reads lazily: this touches what is read of every class, so that a broken one fails here. */
  private static ClassModel parse(final byte[] bytes, final String source) {
    try {
      final var model = ClassFile.of().parse(bytes);
      supertypes(model);
      model.findAttribute(Attributes.sourceFile()).ifPresent(a -> a.sourceFile().stringValue());
      model.methods().forEach(m -> ref(model, m));
      return model;
    } catch (final IllegalArgumentException e) {
      throw new Failure("cannot read the class file " + source + ": " + e.getMessage());
    }
  }

  /** A project class, else one of the running JDK, else of the first jar of the module's classpath, then others'. */
  private Optional<ClassModel> find(final String name, final Path module) {
    final var own = project.get(name);
    if (own != null) {
      return Optional.of(own);
    }
    final var jdk = library.computeIfAbsent(new Source(null, name), this::readJdk);
    return jdk.isPresent() ? jdk
        : Stream.concat(Stream.of(module), modules.stream()).map(m -> jarOf.getOrDefault(m, Map.of()).get(name))
            .filter(Objects::nonNull).findFirst()
            .flatMap(jar -> library.computeIfAbsent(new Source(jar, name), this::readJar));
  }

  private Optional<ClassModel> readJdk(final Source source) {
    final var module = jdkPackages.get(packageOf(source.name()).replace('/', '.').replaceFirst("\\.$", ""));
    if (module == null) {
      return Optional.empty();
    }
    try (var reader = module.open()) {
      final var in = reader.open(source.name() + ".class");
      if (in.isEmpty()) {
        return Optional.empty();
      }
      try (var stream = in.get()) {
        return Optional.of(parse(stream.readAllBytes(), source.name()));
      }
    } catch (final IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  private Optional<ClassModel> readJar(final Source source) {
    final var jar = jars.get(source.jar()).file();
    try (var stream = jar.getInputStream(jar.getEntry(source.name() + ".class"))) {
      return Optional.of(parse(stream.readAllBytes(), source.jar() + "!" + source.name()));
    } catch (final IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  private static List<String> supertypes(final ClassModel c) {
    return Stream.concat(c.superclass().stream(), c.interfaces().stream()).map(e -> e.asInternalName()).toList();
  }

  /** The transitive supertypes of a project class, library ones as its module sees them; fails on a missing one. */
  private List<ClassModel> ancestorsOf(final ClassModel c) {
    return ancestors.computeIfAbsent(nameOf(c), name -> {
      final var found = new ArrayList<ClassModel>();
      final var seen = new HashSet<String>();
      final var todo = new ArrayDeque<>(supertypes(c));
      while (!todo.isEmpty()) {
        final var type = todo.poll();
        if (seen.add(type)) {
          final var model = find(type, moduleOf.get(name)).orElseThrow(
              () -> new Failure("class " + dotted(name) + ": supertype " + dotted(type) + " cannot be resolved"));
          found.add(model);
          todo.addAll(supertypes(model));
        }
      }
      return found;
    });
  }

  // ---- calls

  /** Also touches the rest of what is read of a project class only, as parse does. */
  private void readCalls(final ClassModel c) {
    try {
      c.methods().forEach(m -> calls.put(ref(c, m), callsOf(m)));
      c.findAttribute(Attributes.record()).ifPresent(r -> r.components().forEach(x -> x.name().stringValue()));
      c.fields().forEach(f -> f.fieldName().stringValue());
      c.methods().forEach(MethodModel::methodTypeSymbol);
      Stream.of(c.fields().stream().flatMap(UnusedMethods::annotations),
          c.methods().stream().flatMap(UnusedMethods::annotations),
          c.methods().stream().flatMap(UnusedMethods::parameterAnnotations))
          .flatMap(a -> a).forEach(Annotation::classSymbol);
    } catch (final IllegalArgumentException e) {
      throw new Failure("cannot read the class " + dotted(nameOf(c)) + ": " + e.getMessage());
    }
  }

  private static Set<Ref> callsOf(final MethodModel m) {
    final var out = new HashSet<Ref>();
    for (final var element : m.code().stream().flatMap(code -> code.elementList().stream()).toList()) {
      switch (element) {
        case InvokeInstruction i ->
          out.add(new Ref(i.owner().asInternalName(), i.name().stringValue(), i.type().stringValue()));
        case InvokeDynamicInstruction i -> {
          addConstant(i.bootstrapMethod(), out);
          i.bootstrapArgs().forEach(a -> addConstant(a, out));
        }
        case ConstantInstruction.LoadConstantInstruction l -> addConstant(l.constantValue(), out);
        default -> { }
      }
    }
    return out;
  }

  /** Method handles, also inside dynamic constants; the kinds up to REF_putStatic access fields. */
  private static void addConstant(final Object constant, final Set<Ref> out) {
    if (constant instanceof DirectMethodHandleDesc h && h.refKind() > MethodHandleInfo.REF_putStatic) {
      out.add(new Ref(internalName(h.owner()), h.methodName(), h.lookupDescriptor()));
    } else if (constant instanceof DynamicConstantDesc<?> d) {
      addConstant(d.bootstrapMethod(), out);
      d.bootstrapArgsList().forEach(a -> addConstant(a, out));
    }
  }

  /** The project method a call reaches, looking in the owner, its superclass, then its interfaces. */
  private Optional<Ref> resolve(final Ref call) {
    final var owner = project.get(call.owner());
    if (owner == null) {
      return Optional.empty();
    }
    if (owner.methods().stream().anyMatch(m -> ref(owner, m).equals(call))) {
      return Optional.of(call);
    }
    return supertypes(owner).stream().flatMap(s -> resolve(new Ref(s, call.name(), call.desc())).stream())
        .findFirst();
  }

  /**
   * The methods of the supertypes that c's method m overrides: same name and erased parameters, or those of a
   * bridge of c that calls m; a package-private one only from c's package.
   */
  private List<Ref> overridden(final ClassModel c, final MethodModel m) {
    final var self = ref(c, m);
    if (!inheritable(m)) {
      return List.of();
    }
    final var params = new HashSet<>(Set.of(self.params()));
    for (final var b : c.methods()) {
      if (b.flags().has(AccessFlag.BRIDGE) && b.methodName().equalsString(self.name())
          && calls.get(ref(c, b)).contains(self)) {
        params.add(ref(c, b).params());
      }
    }
    return ancestorsOf(c).stream()
        .flatMap(a -> a.methods().stream().filter(x -> inheritable(x) && visibleTo(a, x, c)).map(x -> ref(a, x)))
        .filter(x -> x.name().equals(self.name()) && params.contains(x.params())).toList();
  }

  /** What the project method x overrides; nothing for a library method. */
  private Stream<Ref> overriddenBy(final Ref x) {
    final var owner = project.get(x.owner());
    return owner == null ? Stream.empty()
        : owner.methods().stream().filter(m -> ref(owner, m).equals(x)).flatMap(m -> overridden(owner, m).stream());
  }

  /** Whether m, declared by a, is inherited by sub: public, protected, or package-private in sub's package. */
  private static boolean visibleTo(final ClassModel a, final MethodModel m, final ClassModel sub) {
    return m.flags().has(AccessFlag.PUBLIC) || m.flags().has(AccessFlag.PROTECTED)
        || packageOf(nameOf(a)).equals(packageOf(nameOf(sub)));
  }

  // ---- classification

  private List<String> unused() {
    final var inherited = inheritedImplementations();
    final var candidates = new ArrayList<Ref>();
    final var starts = new ArrayList<Ref>();
    for (final var c : project.values()) {
      for (final var m : c.methods()) {
        final var self = ref(c, m);
        final var entry = isEntry(c, m);
        final var candidate = !entry && !neverReported(c, m, self) && overridden(c, m).isEmpty()
            && !inherited.contains(self);
        if (candidate) {
          candidates.add(self);
        } else if (entry || !m.flags().has(AccessFlag.PRIVATE)
            && (!m.flags().has(AccessFlag.SYNTHETIC) || m.flags().has(AccessFlag.BRIDGE))) {
          starts.add(self);
        }
      }
    }
    final var edges = edges();
    final var reached = new HashSet<>(starts);
    final var todo = new ArrayDeque<>(starts);
    while (!todo.isEmpty()) {
      edges.getOrDefault(todo.poll(), Set.of()).stream().filter(reached::add).forEach(todo::add);
    }
    return candidates.stream().filter(r -> !reached.contains(r)).map(UnusedMethods::format).distinct().sorted()
        .toList();
  }

  /** Each project method to the project methods its calls reach. */
  private Map<Ref, Set<Ref>> edges() {
    final var edges = new HashMap<Ref, Set<Ref>>();
    calls.forEach((from, called) -> edges.put(from,
        called.stream().flatMap(call -> targets(call).stream()).collect(Collectors.toSet())));
    return edges;
  }

  /**
   * The project methods a call reaches: the one it resolves to, the inheritable declarations of its name and
   * parameters among the owner's project ancestors (B.foo runs for new C().foo() with a static A.foo and a
   * default B.foo, though resolve stops at A.foo), and what each of those overrides.
   */
  private Set<Ref> targets(final Ref call) {
    final var found = new HashSet<Ref>();
    resolve(call).ifPresent(found::add);
    final var owner = project.get(call.owner());
    if (owner != null) {
      ancestorsOf(owner).stream().filter(a -> project.containsKey(nameOf(a)))
          .flatMap(a -> a.methods().stream().filter(x -> inheritable(x) && visibleTo(a, x, owner)).map(x -> ref(a, x)))
          .filter(x -> x.signature().equals(call.signature())).forEach(found::add);
    }
    found.addAll(found.stream().flatMap(this::overriddenBy).toList());
    return found;
  }

  /**
   * Superclass methods that implement an interface method for a project subclass, as in Sub extends Base
   * implements I: each interface method among the ancestors is looked up from the subclass up its
   * superclasses.
   */
  private Set<Ref> inheritedImplementations() {
    final var inherited = new HashSet<Ref>();
    for (final var sub : project.values()) {
      ancestorsOf(sub).stream().filter(t -> t.flags().has(AccessFlag.INTERFACE))
          .flatMap(t -> t.methods().stream().filter(UnusedMethods::inheritable).map(m -> ref(t, m).signature()))
          .distinct().forEach(wanted -> inheritedImplementation(sub, wanted).ifPresent(inherited::add));
    }
    return inherited;
  }

  /**
   * The first public non-static method of that signature from sub up its superclasses, when a project class
   * declares it. One that sub declares itself stops the search; it is an override, so listing it changes nothing.
   */
  private Optional<Ref> inheritedImplementation(final ClassModel sub, final String signature) {
    final var module = moduleOf.get(nameOf(sub));
    for (var type = Optional.of(sub); type.isPresent(); type = type.get().superclass()
        .flatMap(s -> find(s.asInternalName(), module))) {
      final var declaring = type.get();
      final var method = declaring.methods().stream().filter(m -> m.flags().has(AccessFlag.PUBLIC)
          && !m.flags().has(AccessFlag.STATIC) && ref(declaring, m).signature().equals(signature)).findFirst();
      if (method.isPresent()) {
        return project.containsKey(nameOf(declaring)) ? Optional.of(ref(declaring, method.get())) : Optional.empty();
      }
    }
    return Optional.empty();
  }

  /** Whether m can override or be overridden: it is not private, static or a constructor. */
  private static boolean inheritable(final MethodModel m) {
    return !m.flags().has(AccessFlag.PRIVATE) && !m.flags().has(AccessFlag.STATIC)
        && !m.methodName().stringValue().startsWith("<");
  }

  private boolean neverReported(final ClassModel c, final MethodModel m, final Ref self) {
    final var method = self.name() + self.desc();
    final var type = "L" + self.owner() + ";";
    // javac marks a bridge synthetic too
    return m.flags().has(AccessFlag.PRIVATE) || m.flags().has(AccessFlag.SYNTHETIC)
        || method.startsWith("<")
        || method.equals("main()V") || method.equals("main([Ljava/lang/String;)V")
        || c.flags().has(AccessFlag.ENUM)
            && (method.equals("values()[" + type) || method.equals("valueOf(Ljava/lang/String;)" + type))
        || c.findAttribute(Attributes.record()).stream().flatMap(r -> r.components().stream())
            .anyMatch(r -> method.startsWith(r.name().stringValue() + "()"))
        || c.flags().has(AccessFlag.ANNOTATION)
        || generated.contains(self.owner());
  }

  private boolean isEntry(final ClassModel c, final MethodModel m) {
    return annotations(m).anyMatch(this::counts)
        || parameterAnnotations(m).map(a -> internalName(a.classSymbol()))
            .anyMatch(name -> PARAMETER_ENTRIES.contains(name) && !project.containsKey(name))
        || isAccessorOfAnnotatedField(c, m);
  }

  /**
   * get or is without parameters, or set with one, and not static, then the name of a field of c with an
   * annotation that counts, ignoring case and the field's own leading "is".
   */
  private boolean isAccessorOfAnnotatedField(final ClassModel c, final MethodModel m) {
    final var accessor = ACCESSOR.matcher(m.methodName().stringValue());
    if (m.flags().has(AccessFlag.STATIC) || !accessor.matches()
        || m.methodTypeSymbol().parameterCount() != (accessor.group(1).equals("set") ? 1 : 0)) {
      return false;
    }
    final var property = accessor.group(2);
    return c.fields().stream().filter(f -> {
      final var field = f.fieldName().stringValue();
      return field.equalsIgnoreCase(property) || field.equalsIgnoreCase("is" + property);
    }).flatMap(UnusedMethods::annotations).anyMatch(a -> counts(a) && !INJECTION.contains(simpleName(a)));
  }

  private static Stream<Annotation> annotations(final AttributedElement e) {
    return Stream.concat(
        e.findAttribute(Attributes.runtimeVisibleAnnotations()).stream().flatMap(a -> a.annotations().stream()),
        e.findAttribute(Attributes.runtimeInvisibleAnnotations()).stream().flatMap(a -> a.annotations().stream()));
  }

  private static Stream<Annotation> parameterAnnotations(final MethodModel m) {
    return Stream.concat(
        m.findAttribute(Attributes.runtimeVisibleParameterAnnotations()).stream()
            .flatMap(a -> a.parameterAnnotations().stream()),
        m.findAttribute(Attributes.runtimeInvisibleParameterAnnotations()).stream()
            .flatMap(a -> a.parameterAnnotations().stream()))
        .flatMap(List::stream);
  }

  private boolean counts(final Annotation annotation) {
    final var name = internalName(annotation.classSymbol());
    return !name.startsWith("java/lang/") && !project.containsKey(name) && !NEUTRAL.contains(simpleName(annotation));
  }

  private static String simpleName(final Annotation annotation) {
    final var name = internalName(annotation.classSymbol());
    return name.substring(Math.max(name.lastIndexOf('/'), name.lastIndexOf('$')) + 1);
  }

  // ---- names

  private static Ref ref(final ClassModel c, final MethodModel m) {
    return new Ref(nameOf(c), m.methodName().stringValue(), m.methodType().stringValue());
  }

  private static String nameOf(final ClassModel c) {
    return c.thisClass().asInternalName();
  }

  private static String internalName(final ClassDesc d) {
    final var descriptor = d.descriptorString();
    return d.isArray() ? descriptor : descriptor.substring(1, descriptor.length() - 1);
  }

  /** The package of an internal class name with its trailing slash, "" for the default package. */
  private static String packageOf(final String name) {
    return name.substring(0, name.lastIndexOf('/') + 1);
  }

  private static String dotted(final String internalName) {
    return internalName.replace('/', '.');
  }

  private static String typeName(final ClassDesc d) {
    return d.isArray() ? typeName(d.componentType()) + "[]"
        : d.isPrimitive() ? d.displayName() : dotted(internalName(d));
  }

  private static String format(final Ref m) {
    final var params = MethodTypeDesc.ofDescriptor(m.desc()).parameterList().stream().map(UnusedMethods::typeName)
        .collect(Collectors.joining(","));
    return dotted(m.owner()) + "#" + m.name() + "(" + params + ")";
  }
}
