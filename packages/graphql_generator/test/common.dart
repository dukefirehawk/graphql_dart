import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:graphql_generator2/graphql_generator2.dart';
import 'package:test/test.dart';

const _imports = '''
import 'package:angel3_serialize/angel3_serialize.dart';
import 'package:graphql_schema2/graphql_schema2.dart';
''';

/// The library of [source], with the directives [imports] before its `part`.
String _library(String source, String imports) =>
    "$_imports$imports\npart 'model.g.dart';\n$source";

/// The code [graphQLBuilder] generates of [source], a library of the package
/// `a` with the other libraries [others], by their paths, and the directives
/// [imports] before its `part`.
///
/// Fails the test if the builder logs an error, so that a builder that throws
/// does not pass as one that generated nothing; or adds them to
/// [expectedErrors], if given.
Future<String> generate(
  String source, {
  Map<String, String> others = const {},
  String imports = '',
  List<String>? expectedErrors,
}) async {
  var readerWriter = TestReaderWriter(rootPackage: 'a');
  await readerWriter.testing.loadIsolateSources();
  var errors = <String>[];
  await testBuilder(
    graphQLBuilder(BuilderOptions.empty),
    {
      'a|lib/model.dart': _library(source, imports),
      for (var MapEntry(:key, :value) in others.entries) 'a|lib/$key': value,
    },
    rootPackage: 'a',
    readerWriter: readerWriter,
    onLog: (log) {
      if (log.level.value >= 1000) errors.add('${log.message} ${log.error}');
    },
  );
  if (expectedErrors != null) {
    expectedErrors.addAll(errors);
    return '';
  }
  expect(errors, isEmpty, reason: 'The builder failed');
  // A hidden output, which the combining builder puts in `model.g.dart`.
  var output = AssetId(
    'a',
    '.dart_tool/build/generated/a/lib/model.graphql_generator2.g.part',
  );
  expect(
    readerWriter.testing.exists(output),
    isTrue,
    reason: 'Nothing was generated',
  );
  return readerWriter.testing.readString(output);
}

/// The errors of compiling the library of [source] with the code generated of
/// it as its part, so that a test fails on generated code that does not
/// compile.
Future<List<String>> compileErrors(
  String source, {
  Map<String, String> others = const {},
  String imports = '',
}) async {
  var generated = await generate(source, others: others, imports: imports);
  return resolveSources(
    {
      'a|lib/model.dart': _library(source, imports),
      'a|lib/model.g.dart': "part of 'model.dart';\n$generated",
      for (var MapEntry(:key, :value) in others.entries) 'a|lib/$key': value,
    },
    (resolver) async {
      var library = await resolver.libraryFor(AssetId('a', 'lib/model.dart'));
      var result = await library.session.getResolvedLibraryByElement(library);
      if (result is! ResolvedLibraryResult) return ['Not resolved: $result'];
      return [
        for (var unit in result.units)
          for (var diagnostic in unit.diagnostics)
            if (diagnostic.severity == Severity.error)
              '${unit.uri}: ${diagnostic.message}',
      ];
    },
    readAllSourcesFromFilesystem: true,
    rootPackage: 'a',
  );
}
