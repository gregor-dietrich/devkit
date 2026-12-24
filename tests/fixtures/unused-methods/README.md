# Corpus of the unused-methods check

`tests/run.sh java` compiles this tree and runs
`scripts/java/UnusedMethods.java` on it; without accepted methods, the program
must print exactly `expected.txt`. `unused_methods_accepting` also runs it with
some, and derives what it expects from that file.

- `stub/`: the sources of a library jar, the annotations and base types the
  other modules see on their classpath.
- `core/`: a module (its sources in `src/main/java`). It sees the stub jar.
- `core/generated/`: copied under `core/target/generated-sources` before
  compiling, so its classes count as generated.
- `app/`: a module that depends on `core` and the stub jar.

The comment of a method under test says "Reported:" or "Not reported:", with
the rule behind it. To add a case, add the method with that comment, run the
java part of `tests/run.sh`, and take the new line from the diff the corpus
check prints into `expected.txt`, which stays sorted. A case that needs a
project of its own goes into `tests/run.sh`, beside `unused_methods_edges`.
