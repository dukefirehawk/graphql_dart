import 'package:graphql_parser2/graphql_parser2.dart';
import 'package:graphql_schema2/graphql_schema2.dart';
import 'package:graphql_server2/graphql_server2.dart';
import 'package:test/test.dart';

/// The validation rules of the specification, and what valid requests give:
/// https://spec.graphql.org/October2021/#sec-Validation
void main() {
  var calls = <String>[];
  Map<String, dynamic>? received;
  setUp(() {
    calls.clear();
    received = null;
  });

  var named = objectType(
    'Named',
    isInterface: true,
    fields: [field('name', graphQLString)],
  );
  var user = objectType('User', fields: [field('name', graphQLString)]);
  var cat = objectType('Cat', fields: [field('meow', graphQLString)]);
  var inner = GraphQLInputObjectType(
    'Inner',
    inputFields: [
      inputField('a', graphQLInt),
      inputField('b', graphQLInt, defaultValue: 2),
    ],
  );
  var outer = GraphQLInputObjectType(
    'Outer',
    inputFields: [
      inputField('inner', inner, defaultValue: {'a': 1}),
      inputField('n', graphQLInt),
    ],
  );
  // A scalar whose conversion fails with an error of its own.
  var fragile = _Fragile();

  var graphQL = GraphQL(
    graphQLSchema(
      queryType: objectType(
        'Query',
        interfaces: [named],
        fields: [
          field('name', graphQLString, resolve: (_, _) => 'root'),
          field('user', user, resolve: (_, _) => {'name': 'a'}),
          field('users', listOf(user), resolve: (_, _) => []),
          field('pet', GraphQLUnionType('Pet', [cat]), resolve: (_, _) => null),
          field('whole', graphQLFloat, resolve: (_, _) => 10),
          field('wholes', listOf(graphQLFloat), resolve: (_, _) => [1, 2.5]),
          field('infinite', graphQLFloat, resolve: (_, _) => double.infinity),
          field(
            'echo',
            graphQLString,
            inputs: [
              GraphQLFieldInput('s', graphQLString, defaultValue: 'default'),
              GraphQLFieldInput('n', graphQLInt),
              GraphQLFieldInput('f', graphQLFloat),
              GraphQLFieldInput('list', listOf(graphQLInt)),
              GraphQLFieldInput('outer', outer, defaultValue: {'n': 3}),
              GraphQLFieldInput('fragile', fragile),
            ],
            resolve: (_, args) {
              received = args;
              return 'echo';
            },
          ),
          field(
            'required',
            graphQLString,
            inputs: [GraphQLFieldInput('id', graphQLId.nonNullable())],
            resolve: (_, args) => '${args['id']}',
          ),
        ],
      ),
      mutationType: objectType(
        'Mutation',
        fields: [
          field(
            'wipe',
            graphQLBoolean,
            resolve: (_, _) {
              calls.add('wipe');
              return true;
            },
          ),
        ],
      ),
      directiveTypes: [
        GraphQLDirectiveType(
          'cache',
          locations: {DirectiveLocation.field},
          inputFields: [inputField('seconds', graphQLInt.nonNullable())],
        ),
      ],
    ),
  );

  Future<Map<String, dynamic>> run(
    String text, [
    Map<String, dynamic> variables = const {},
  ]) async => await graphQL.parseAndExecute(text, variableValues: variables);

  Future<GraphQLException> failure(
    String text, [
    Map<String, dynamic> variables = const {},
  ]) async {
    Object? result;
    try {
      result = await run(text, variables);
    } on GraphQLException catch (e) {
      return e;
    }
    fail('Succeeded with $result');
  }

  /// The rules, each with invalid requests and what their only error has.
  const rules = {
    'known argument names': [
      ('{ echo(nope: 1) }', 'Unknown argument "nope" of field "echo".'),
      ('{ __typename(a: 1) }', 'Unknown argument "a" of field "__typename".'),
      (
        '{ name @include(if: true, a: 1) }',
        'Unknown argument "a" of directive "@include".',
      ),
    ],
    'unique argument names': [
      ('{ echo(n: 1, n: 2) }', 'only one argument named "n"'),
    ],
    'provided required arguments': [
      ('{ required }', 'Missing value for argument "id" of field "required".'),
      (
        '{ name @skip }',
        'Missing value for argument "if" of directive "@skip".',
      ),
      (
        '{ name @cache }',
        'Missing value for argument "seconds" of directive "@cache".',
      ),
    ],
    'values of correct type': [
      ('{ echo(n: "a") }', 'argument "n"'),
      ('{ echo(f: 1e999) }', 'argument "f"'),
      ('{ required(id: null) }', 'argument "id"'),
      ('{ name @skip(if: 1) }', 'argument "if"'),
      // What a variable is within does not depend on its value.
      (
        r'query($n: Int) { echo(outer: {gone: $n}) }',
        'Unexpected field "gone" for type Outer.',
      ),
      (
        r'query($n: Int) { echo(outer: {n: $n, inner: {b: "x"}}) }',
        'Expected "b" to be',
      ),
      (
        r'query($n: Int) { echo(outer: {n: $n, inner: [{a: "x"}]}) }',
        'Expected "inner" to be an object.',
      ),
      (r'query($n: Int) { echo(list: [$n, "a"]) }', 'Expected "list" to be'),
      (r'query($n: Int) { echo(n: [$n]) }', 'Expected "n" to be'),
    ],
    'unique input field names': [
      ('{ echo(outer: {n: 1, n: 2}) }', 'only one input field named "n"'),
      (
        '{ echo(outer: {inner: {a: 1, a: 2}}) }',
        'only one input field named "a"',
      ),
    ],
    'known directives': [
      ('{ name @nope }', 'Unknown directive "@nope".'),
      ('{ ... @nope { name } }', 'Unknown directive "@nope".'),
      ('query @nope { name }', 'Unknown directive "@nope".'),
      ('{ ...F @nope } fragment F on Query { name }', 'Unknown directive'),
      (r'query($n: Int @nope) { echo(n: $n) }', 'Unknown directive "@nope".'),
      (
        'query @skip(if: true) { name }',
        'Directive "@skip" cannot be used here.',
      ),
      (
        r'query($n: Int @skip(if: true)) { echo(n: $n) }',
        'Directive "@skip" cannot be used here.',
      ),
      (
        '{ ... @cache(seconds: 1) { name } }',
        'Directive "@cache" cannot be used here.',
      ),
      (
        r'{ name @jsonpath(path: "$.a") }',
        'Directive "@jsonpath" cannot be used here.',
      ),
    ],
    'unique directives per location': [
      ('{ name @skip(if: false) @skip(if: false) }', 'only once'),
    ],
    'leaf field selections': [
      (
        '{ user }',
        'Field "user" must have a selection of the fields of type "User".',
      ),
      ('{ users }', 'Field "users" must have a selection'),
      ('{ pet }', 'Field "pet" must have a selection'),
      ('{ name { a } }', 'Field "name" cannot have a selection'),
      ('{ __typename { id } }', 'Field "__typename" cannot have a selection'),
    ],
    'fragments on composite types': [
      ('{ ... on String { a } }', 'A fragment cannot be on type "String".'),
      (
        '{ ...F } fragment F on Int { a }',
        'A fragment cannot be on type "Int".',
      ),
    ],
    'possible fragment spreads': [
      (
        '{ user { ... on Cat { meow } } }',
        'A fragment on type "Cat" can never apply to type "User".',
      ),
      (
        '{ user { ...F } } fragment F on Query { name }',
        'A fragment on type "Query" can never apply to type "User".',
      ),
      (
        '{ user { ... on Named { name } } }',
        'A fragment on type "Named" can never apply to type "User".',
      ),
      (
        '{ pet { ... on User { name } } }',
        'A fragment on type "User" can never apply to type "Pet".',
      ),
      (
        '{ ... on Named { ... on User { name } } }',
        'A fragment on type "User" can never apply to type "Named".',
      ),
    ],
    'unique operation names': [
      (
        'query A { name } query A { whole }',
        'There can be only one operation named "A".',
      ),
      (
        'query A { name } mutation A { wipe }',
        'There can be only one operation named "A".',
      ),
    ],
    'lone anonymous operation': [
      (
        '{ name } query A { name }',
        'An operation without a name must be the only one.',
      ),
      ('query A { name } { name }', 'must be the only one'),
      ('{ name } { name }', 'must be the only one'),
    ],
    'no fragment cycles': [
      ('{ ...F } fragment F on Query { ...F }', 'within itself'),
    ],
    'unique variable names': [
      (
        r'query($n: Int, $n: Int) { echo(n: $n) }',
        r'There can be only one variable named "$n".',
      ),
    ],
    'variables are input types': [
      (
        r'query($u: User) { name }',
        r'Variable "$u" cannot be of type "User", which is not an input type.',
      ),
      (r'query($u: [User!]!) { name }', 'which is not an input type'),
      (r'query($u: Named) { name }', 'which is not an input type'),
    ],
    'known type names': [
      (r'query($n: Nope) { name }', 'Unknown type "Nope".'),
      (r'query($n: [Nope!]) { name }', 'Unknown type "[Nope!]".'),
    ],
    'no undefined variables': [
      (r'{ echo(n: $n) }', r'Variable "$n" is not defined.'),
      (r'{ echo(list: [$n]) }', r'Variable "$n" is not defined.'),
      (r'{ name @skip(if: $n) }', r'Variable "$n" is not defined.'),
    ],
    'variables in allowed positions': [
      (
        r'query($s: String) { echo(n: $s) }',
        r'Variable "$s" of type "String" cannot be used for argument "n"',
      ),
      (
        r'query($l: [Int]) { echo(n: $l) }',
        r'Variable "$l" of type "[Int]" cannot be used',
      ),
      (
        r'query($s: String) { name @skip(if: $s) }',
        r'Variable "$s" of type "String" cannot be used for argument "if"',
      ),
    ],
  };
  for (var MapEntry(key: rule, value: requests) in rules.entries) {
    group('$rule:', () {
      for (var (text, message) in requests) {
        test(text, () async {
          var e = await failure(text);
          expect(e.hasData, isFalse);
          expect(e.errors.first.locations, isNotEmpty);
          expect(e.errors.first.message, contains(message));
          expect(received, isNull);
        });
      }
    });
  }

  test('operation names are checked for the operation that runs too', () async {
    for (var text in [
      'query A { name } query A { whole }',
      'query A { name } { name }',
    ]) {
      await expectLater(
        graphQL.parseAndExecute(text, operationName: 'A'),
        throwsA(isA<GraphQLException>()),
        reason: text,
      );
    }
    expect(
      await graphQL.parseAndExecute(
        'query A { name } query B { whole }',
        operationName: 'A',
      ),
      {'name': 'root'},
    );
  });

  test('fragments on types that overlap can be used', () async {
    // Both have Fish, though neither extends the other.
    var swims = objectType(
      'Swims',
      isInterface: true,
      fields: [field('name', graphQLString)],
    );
    // No type implements it.
    var empty = objectType(
      'Empty',
      isInterface: true,
      fields: [field('name', graphQLString)],
    );
    var fish = objectType(
      'Fish',
      interfaces: [swims],
      fields: [field('name', graphQLString)],
    );
    var animal = GraphQLUnionType('Animal', [fish, cat]);
    var overlapping = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field('animal', animal, resolve: (_, _) => {'name': 'nemo'}),
            field('swims', swims, resolve: (_, _) => {'name': 'nemo'}),
            field('fish', fish, resolve: (_, _) => {'name': 'nemo'}),
            field('empty', empty, resolve: (_, _) => null),
          ],
        ),
      ),
    );
    for (var (name, on) in [
      ('animal', 'Swims'),
      ('animal', 'Fish'),
      ('swims', 'Animal'),
      ('swims', 'Fish'),
      ('fish', 'Animal'),
      ('fish', 'Swims'),
    ]) {
      for (var text in [
        '{ $name { ... on $on { __typename } } }',
        '{ $name { ...F } } fragment F on $on { __typename }',
      ]) {
        expect(await overlapping.parseAndExecute(text), {
          name: {'__typename': 'Fish'},
        }, reason: text);
      }
    }
    expect(
      await overlapping.parseAndExecute(
        '{ empty { ... on Swims { name } } swims { ... on Empty { name } } }',
      ),
      {'empty': null, 'swims': isEmpty},
    );
  });

  group('validateDocument', () {
    List<GraphQLExceptionError> validate(String text, [GraphQL? server]) {
      var parser = Parser(scan(text));
      var document = parser.parseDocument();
      expect(parser.errors, isEmpty);
      return (server ?? graphQL).validateDocument(document);
    }

    test('gives the errors a request is rejected for', () async {
      for (var (text, _) in rules.values.expand((requests) => requests)) {
        expect(
          validate(text).map((e) => e.toJson()),
          (await failure(text)).errors.map((e) => e.toJson()),
          reason: text,
        );
      }
    });

    test('runs nothing', () {
      expect(validate('mutation { wipe }'), isEmpty);
      expect(validate('{ echo(n: 1) __schema { types { name } } }'), isEmpty);
      expect(calls, isEmpty);
      expect(received, isNull);
    });

    test('checks every operation, and tells shared errors once', () {
      expect(
        validate(
          'query A { a ...F } query B { b ...F } query B { ...F } '
          'fragment F on Query { c }',
        ).map((e) => e.message),
        [
          'There can be only one operation named "B".',
          'Cannot query field "a" on type "Query".',
          'Cannot query field "c" on type "Query".',
          'Cannot query field "b" on type "Query".',
        ],
      );
    });

    test('finds limits and conflicts', () {
      expect(
        validate('{ x: name x: whole }').single.message,
        contains('conflict'),
      );
      var limited = GraphQL(graphQLSchema(queryType: user), maxFields: 1);
      expect(
        validate('{ a: name b: name }', limited).single.message,
        contains('more than 1 fields'),
      );
    });

    test('needs an operation', () {
      expect(
        validate('fragment F on Query { name }').single.message,
        'This document does not define any operations.',
      );
    });

    test('leaves the values of variables to the request', () {
      expect(validate(r'query($id: ID!) { required(id: $id) }'), isEmpty);
    });

    test('sees changes of the document', () {
      var document = Parser(scan('{ ...F } fragment F on Query { name }'))
          .parseDocument();
      expect(graphQL.validateDocument(document), isEmpty);
      document.definitions.removeLast();
      expect(
        graphQL.validateDocument(document).single.message,
        'Unknown fragment "F".',
      );
    });
  });

  test('a variable cannot run the resolvers of a mutation', () async {
    for (var type in ['Mutation', 'Mutation!', '[Mutation]']) {
      var value = type.startsWith('[') ? '[{wipe: true}]' : '{wipe: true}';
      var e = await failure('query(\$m: $type = $value) { __typename }');
      expect(e.errors.single.message, contains('not an input type'));
      await failure('query(\$m: $type) { __typename }', {
        'm': {'wipe': true},
      });
    }
    expect(calls, isEmpty);
  });

  test('directives of the schema can be used', () async {
    expect(await run('{ name @cache(seconds: 1) }'), {'name': 'root'});
  });

  test('the error of a custom type is that of its field', () async {
    var e = await failure('{ name echo(fragile: "a") }');
    expect(e.data, {'name': 'root', 'echo': null});
    expect(e.errors.single.path, ['echo']);
  });

  test('introspection lists the directives', () async {
    var result = await run(
      '{ __schema { directives { name args { name type { kind } } } } }',
    );
    var directives = {
      for (var d in result['__schema']['directives'] as List)
        d['name']: d['args'],
    };
    expect(directives.keys, containsAll(['skip', 'include', 'cache']));
    for (var name in ['skip', 'include']) {
      expect(directives[name], [
        {
          'name': 'if',
          'type': {'kind': 'NON_NULL'},
        },
      ]);
    }
  });

  group('null', () {
    test('for a variable is not replaced by a default', () async {
      await run(r'query($s: String) { echo(s: $s) }', {'s': null});
      expect(received, containsPair('s', null));
      await run(r'query($s: String = "x") { echo(s: $s) }', {'s': null});
      expect(received, containsPair('s', null));
    });

    test('for an omitted variable is', () async {
      await run(r'query($s: String) { echo(s: $s) }');
      expect(received, containsPair('s', 'default'));
      await run(r'query($s: String = "x") { echo(s: $s) }');
      expect(received, containsPair('s', 'x'));
      await run(r'query($s: String = null) { echo(s: $s) }');
      expect(received, containsPair('s', null));
    });

    test('is rejected for a non-null variable with a default', () async {
      await failure(r'query($n: Int! = 1) { echo(n: $n) }', {'n': null});
    });
  });

  group('defaults of input objects have those of their fields', () {
    test('as the default of an argument', () async {
      await run('{ echo }');
      expect(received!['outer'], {
        'n': 3,
        'inner': {'a': 1, 'b': 2},
      });
    });

    test('as the default of a field', () async {
      await run('{ echo(outer: {}) }');
      expect(received!['outer'], {
        'inner': {'a': 1, 'b': 2},
      });
    });
  });

  test('whole numbers are Floats', () async {
    var result = await run('{ whole wholes }');
    expect(result, {
      'whole': 10.0,
      'wholes': [1.0, 2.5],
    });
    expect(result['whole'], isA<double>());
  });

  test('infinity is an error of its field', () async {
    var e = await failure('{ name infinite }');
    expect(e.data, {'name': 'root', 'infinite': null});
    expect(e.errors.single.message, contains('cannot represent Infinity'));
  });

  test('a fragment can be on an interface of the query type', () async {
    expect(await run('{ ... on Named { name } }'), {'name': 'root'});
    expect(await run('{ ...F } fragment F on Named { name }'), {
      'name': 'root',
    });
    expect(await run('{ ... on Query { name } }'), {'name': 'root'});
  });

  test('fragments can be on the polymorphicName of the query type', () async {
    var schema = graphQLSchema(
      queryType: objectType(
        'Query',
        description: 'All of it.',
        polymorphicName: 'RootQ',
        fields: [field('a', graphQLString, resolve: (_, _) => 'x')],
      ),
    );
    for (var introspect in [true, false]) {
      var graphQL = GraphQL(schema, introspect: introspect);
      for (var text in [
        '{ ...F } fragment F on RootQ { a }',
        '{ ... on RootQ { a } }',
        '{ ... on Query { a } }',
      ]) {
        expect(await graphQL.parseAndExecute(text), {'a': 'x'}, reason: text);
      }
    }
    expect(
      await GraphQL(schema).parseAndExecute(
        '{ __schema { queryType { name description } types { name } } }',
      ),
      {
        '__schema': allOf(
          containsPair('queryType', {
            'name': 'Query',
            'description': 'All of it.',
          }),
          containsPair(
            'types',
            predicate<Object?>(
              (types) =>
                  (types as List).where((t) => t['name'] == 'Query').length ==
                  1,
              'lists Query once',
            ),
          ),
        ),
      },
    );
  });

  test('fragments can be on a polymorphicName', () async {
    var dog = GraphQLObjectType('Dog', null, polymorphicName: 'dog')
      ..fields.add(field('bark', graphQLString));
    var pet = GraphQLUnionType('Pet', [dog]);
    var pets = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field('dog', dog, resolve: (_, _) => {'bark': 'woof'}),
            field('pet', pet, resolve: (_, _) => {'bark': 'woof'}),
          ],
        ),
      ),
    );
    for (var text in [
      '{ dog { ... on dog { bark } } }',
      '{ dog { ...F } } fragment F on dog { bark }',
      '{ dog { ... { ...F } } } fragment F on dog { ... on dog { bark } }',
    ]) {
      expect(await pets.parseAndExecute(text), {
        'dog': {'bark': 'woof'},
      }, reason: text);
      var ofPet = text.replaceFirst('{ dog', '{ pet');
      expect(await pets.parseAndExecute(ofPet), {
        'pet': {'bark': 'woof'},
      }, reason: ofPet);
    }
  });

  test(
    'a polymorphicName does not apply to other types of its union',
    () async {
      var dog = GraphQLObjectType('Dog', null, polymorphicName: 'D')
        ..fields.add(field('bark', graphQLString));
      var pets = GraphQL(
        graphQLSchema(
          queryType: objectType(
            'Query',
            fields: [
              field(
                'pets',
                listOf<dynamic, dynamic>(GraphQLUnionType('Pet', [dog, cat])),
                resolve: (_, _) => [
                  {'bark': 'woof'},
                  {'meow': 'purr'},
                ],
              ),
            ],
          ),
        ),
      );
      for (var text in [
        '{ pets { ... on D { bark } ... on Cat { meow } } }',
        '{ pets { ...F ... on Cat { meow } } } fragment F on D { bark }',
      ]) {
        expect(await pets.parseAndExecute(text), {
          'pets': [
            {'bark': 'woof'},
            {'meow': 'purr'},
          ],
        }, reason: text);
      }
    },
  );

  test('a bad path of @jsonpath is told to the client', () async {
    var e = await failure(
      r'query($n: Int @jsonpath(path: "a")) { echo(n: $n) }',
    );
    expect(e.errors.single.message, startsWith('Bad JSON path "a"'));
  });

  test('many fragments are checked and run in little time', () async {
    const n = 20000;
    var text = StringBuffer('{');
    for (var i = 0; i < n; i++) {
      text.write(' ...F$i');
    }
    text.write(' }');
    for (var i = 0; i < n; i++) {
      text.write(' fragment F$i on Query { name }');
    }
    var watch = Stopwatch()..start();
    expect(await run('$text'), {'name': 'root'});
    // It took more than 20 seconds when it grew with the square of [n].
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
  });

  group('an interface that extends another', () {
    var node = objectType(
      'Node',
      isInterface: true,
      fields: [field('id', graphQLString)],
    );
    var animal = objectType(
      'Animal',
      isInterface: true,
      interfaces: [node],
      fields: [field('id', graphQLString)],
    );
    objectType(
      'Dog',
      interfaces: [animal],
      fields: [field('id', graphQLString), field('bark', graphQLString)],
    );
    var nodes = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field<dynamic, dynamic>(
              'node',
              node,
              resolve: (_, _) => {'id': '1', 'bark': 'woof'},
            ),
          ],
        ),
      ),
    );

    test('is not the type of a value', () async {
      expect(
        await nodes.parseAndExecute(
          '{ node { __typename id ... on Dog { bark } ... on Animal { a: id } '
          '} }',
        ),
        {
          'node': {'__typename': 'Dog', 'id': '1', 'bark': 'woof', 'a': '1'},
        },
      );
    });

    test('is not a possible type in introspection', () async {
      expect(
        await nodes.parseAndExecute(
          '{ __type(name: "Node") { possibleTypes { name } } }',
        ),
        {
          '__type': {
            'possibleTypes': [
              {'name': 'Dog'},
            ],
          },
        },
      );
    });
  });

  test('types of the arguments of directives are known', () async {
    var color = enumTypeFromStrings('Color', ['RED']);
    var graphQL = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [field('a', graphQLString, resolve: (_, _) => 'a')],
        ),
        directiveTypes: [
          GraphQLDirectiveType(
            'paint',
            locations: {DirectiveLocation.field},
            inputFields: [inputField('c', color.nonNullable())],
          ),
        ],
      ),
    );
    expect(
      await graphQL.parseAndExecute(
        r'query($c: Color!) { a @paint(c: $c) __type(name: "Color") { kind } }',
        variableValues: {'c': 'RED'},
      ),
      {
        'a': 'a',
        '__type': {'kind': 'ENUM'},
      },
    );
  });

  test('introspection lists one type of each name', () async {
    var graphQL = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field(
              'a',
              graphQLNonEmptyString,
              inputs: [GraphQLFieldInput('n', graphQLPositiveInt)],
            ),
          ],
        ),
      ),
    );
    var result = await graphQL.parseAndExecute(
      '{ __schema { types { name } } __type(name: "Int") { description } }',
    );
    var names = [for (var t in result['__schema']['types']) t['name']];
    expect(names, hasLength(names.toSet().length));
    expect(names, containsAll(['Int', 'String', 'Query', '__Type']));
    expect(result['__type']['description'], graphQLInt.description);
  });

  test('a scalar of the schema can be named DateTime', () async {
    GraphQL of(GraphQLType<dynamic, dynamic> type) => GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field(
              'at',
              graphQLString,
              inputs: [GraphQLFieldInput<dynamic, dynamic>('t', type)],
              resolve: (_, args) => '${args['t']}',
            ),
          ],
        ),
      ),
    );
    const query = r'query($t: DateTime) { at(t: $t) }';
    expect(
      await of(_DateTime()).parseAndExecute(query, variableValues: {'t': '@5'}),
      {'at': 'mine @5'},
    );
    // Without one, it is another name of Date.
    expect(
      await of(graphQLDate).parseAndExecute(
        query,
        variableValues: {'t': '2020-01-02T00:00:00.000Z'},
      ),
      {'at': '2020-01-02 00:00:00.000Z'},
    );
  });

  group('a request that selects too much', () {
    late GraphQLObjectType deep;
    deep = objectType(
      'Deep',
      fields: [field('n', graphQLInt, resolve: (_, _) => 1)],
    );
    deep.fields.add(field('self', deep, resolve: (_, _) => Object()));
    GraphQL of({int? maxFields = 50000}) => GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [field('deep', deep, resolve: (_, _) => Object())],
        ),
      ),
      maxFields: maxFields,
    );

    /// Doubles the selected fields with each of [levels].
    String doubling(int levels) => [
      '{ deep { ...F0 } }',
      for (var i = 0; i < levels; i++)
        'fragment F$i on Deep { a: self { ...F${i + 1} } '
            'b: self { ...F${i + 1} } }',
      'fragment F$levels on Deep { n }',
    ].join(' ');

    Matcher fails(String message) => throwsA(
      isA<GraphQLException>().having(
        (e) => e.errors.single.message,
        'message',
        contains(message),
      ),
    );

    test('through fragments, is rejected at once', () async {
      // More levels than an int could count.
      for (var levels in [18, 100]) {
        var watch = Stopwatch()..start();
        await expectLater(
          of().parseAndExecute(doubling(levels)),
          fails('selects more than 50000 fields'),
        );
        expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      }
      expect(await of().parseAndExecute(doubling(5)), isMap);
    });

    test('has a limit that can be changed', () async {
      // `deep`, `a` and `b`, and `n` in each.
      var query = doubling(1);
      expect(await of(maxFields: 5).parseAndExecute(query), {
        'deep': {
          'a': {'n': 1},
          'b': {'n': 1},
        },
      });
      await expectLater(
        of(maxFields: 4).parseAndExecute(query),
        fails('selects more than 4 fields'),
      );
      expect(await of(maxFields: null).parseAndExecute(doubling(8)), isMap);
    });

    test('counts fields that are merged once', () async {
      const query =
          '{ deep { ...A ...B n } deep { ...A } } '
          'fragment A on Deep { n } fragment B on Deep { ...A n }';
      expect(await of(maxFields: 2).parseAndExecute(query), {
        'deep': {'n': 1},
      });
    });

    test('by nesting the lists of introspection, is rejected', () async {
      const nested = 'fields { type { ofType { fields { name } } } }';
      expect(
        await of().parseAndExecute(
          '{ __type(name: "Deep") { fields { type { ofType { name } } } '
          'interfaces { name } } }',
        ),
        isMap,
      );
      for (var query in [
        '{ __type(name: "Deep") { $nested } }',
        '{ __schema { types { ...T } } } '
            'fragment T on __Type { possibleTypes { ofType { ...U } } } '
            'fragment U on __Type { x: interfaces { name } }',
      ]) {
        await expectLater(
          of().parseAndExecute(query),
          fails('nests a list of introspection'),
        );
      }
    });

    test('of introspection, is rejected', () async {
      String names(int count) =>
          [for (var i = 0; i < count; i++) 'a$i: name'].join(' ');
      expect(
        await of().parseAndExecute(
          '{ __schema { types { fields { ${names(300)} } } } }',
        ),
        isMap,
      );
      for (var query in [
        '{ __schema { types { fields { ${names(600)} } } } }',
        // Together, though each has fewer.
        '{ a: __schema { types { ...N } } b: __schema { types { ...N } } } '
            'fragment N on __Type { ${names(300)} }',
      ]) {
        await expectLater(
          of(maxFields: null).parseAndExecute(query),
          fails('more than 500 fields of introspection'),
        );
      }
      // Others are not limited to that.
      expect(
        await of().parseAndExecute(
          '{ deep { ${[for (var i = 0; i < 600; i++) 'a$i: n'].join(' ')} } }',
        ),
        isMap,
      );
    });

    test('does not include fields of the schema named so', () async {
      late GraphQLObjectType form;
      form = objectType(
        'Form',
        fields: [field('id', graphQLString, resolve: (_, _) => 'f')],
      );
      form.fields.add(
        field('fields', listOf(form), resolve: (_, _) => [Object()]),
      );
      var graphQL = GraphQL(
        graphQLSchema(
          queryType: objectType(
            'Query',
            fields: [field('form', form, resolve: (_, _) => Object())],
          ),
        ),
      );
      expect(
        await graphQL.parseAndExecute(
          '{ form { fields { fields { fields { id } } } } }',
        ),
        isMap,
      );
    });
  });

  group('a Map that fits several types of a union', () {
    var cat = objectType(
      'Cat',
      fields: [field('name', graphQLString), field('lives', graphQLInt)],
    );
    var dog = objectType(
      'Dog',
      fields: [field('name', graphQLString), field('tricks', graphQLInt)],
    );
    Future<Object?> pet(Map<String, Object?> value) => GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field(
              'pet',
              GraphQLUnionType('Pet', [cat, dog]),
              resolve: (_, _) => value,
            ),
          ],
        ),
      ),
    ).parseAndExecute('{ pet { __typename ... on Dog { name } } }');

    test('is of the type that its __typename names', () async {
      expect(await pet({'__typename': 'Dog', 'name': 'Rex'}), {
        'pet': {'__typename': 'Dog', 'name': 'Rex'},
      });
      expect(await pet({'__typename': 'Cat', 'name': 'Tom'}), {
        'pet': {'__typename': 'Cat'},
      });
    });

    test('is a clear error without one', () async {
      await expectLater(
        pet({'name': 'Rex'}),
        throwsA(
          isA<GraphQLException>().having(
            (e) => e.errors.single.message,
            'message',
            allOf(contains('fits "Cat" and "Dog"'), contains('__typename')),
          ),
        ),
      );
    });
  });

  test('types that differ only in polymorphicName are kept apart', () async {
    var node = objectType(
      'Node',
      isInterface: true,
      fields: [field('name', graphQLString)],
    );
    for (var name in ['A', 'B']) {
      GraphQLObjectType('Thing', null, polymorphicName: name)
        ..fields.add(field('name', graphQLString))
        ..inheritFrom(node);
    }
    var graphQL = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field(
              'node',
              node,
              resolve: (_, _) => {'__typename': 'B', 'name': 'x'},
            ),
          ],
        ),
      ),
      customTypes: node.possibleTypes,
    );
    expect(
      await graphQL.parseAndExecute(
        '{ node { ... on A { a: name } ... on B { b: name } } }',
      ),
      {
        'node': {'b': 'x'},
      },
    );
  });

  test('a repeated argument with a number too large is an error', () async {
    var input = inputObjectType(
      'In',
      inputFields: [inputField('f', graphQLFloat), inputField('c', graphQLInt)],
    );
    var graphQL = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field(
              'echo',
              graphQLString,
              inputs: [GraphQLFieldInput('i', input)],
              resolve: (_, _) => 'x',
            ),
          ],
        ),
      ),
    );
    Future<Object?> run(String a, String b) => graphQL.parseAndExecute(
      'query (\$c: Int) { echo(i: {f: $a, c: \$c}) echo(i: {f: $b, c: \$c}) }',
    );
    Matcher fails(String message) => throwsA(
      isA<GraphQLException>().having(
        (e) => e.errors.map((e) => e.message),
        'messages',
        contains(contains(message)),
      ),
    );

    for (var number in ['1e999', '-1e999']) {
      await expectLater(
        run(number, number),
        fails('Expected "f" to be finite.'),
      );
    }
    await expectLater(run('1.5', '2.5'), fails('arguments differ'));
    expect(await run('1.5', '1.50'), {'echo': 'x'});
  });

  test('a repeated number too large for a Float can be compared', () {
    // One that a scalar of the schema takes is compared as any other.
    List<GraphQLExceptionError> check(String a, String b) =>
        graphQL.validateDocument(
          Parser(
            scan(
              'query (\$n: Int) { echo(fragile: [$a, \$n]) '
              'echo(fragile: [$b, \$n]) }',
            ),
          ).parseDocument(),
        );
    expect(check('1e999', '1e999'), isEmpty);
    expect(
      check('1e999', '-1e999').single.message,
      contains('arguments differ'),
    );
  });

  test('literals with variables are checked but for their values', () async {
    var input = inputObjectType(
      'In',
      inputFields: [
        inputField('id', graphQLInt.nonNullable()),
        inputField('d', graphQLInt.nonNullable(), defaultValue: 1),
        inputField('tags', listOf(graphQLString.nonNullable())),
        inputField('any', _Fragile()),
      ],
    );
    var graphQL = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field(
              'echo',
              graphQLString,
              inputs: [GraphQLFieldInput('i', listOf(input))],
              resolve: (_, _) => 'x',
            ),
          ],
        ),
      ),
    );
    List<String> errors(String literal) => [
      for (var e in graphQL.validateDocument(
        Parser(scan('query (\$x: Int, \$s: String) { echo(i: $literal) }'))
            .parseDocument(),
      ))
        e.message.split('"echo": ').last,
    ];

    expect(errors(r'{id: $x}'), isEmpty);
    expect(errors(r'[{id: 1, tags: [$s, "a"]}, $x]'), isEmpty);
    expect(errors(r'{id: 1, tags: $s}'), isEmpty);
    // A scalar of the schema may take anything.
    expect(errors(r'{id: 1, any: {a: [$x]}}'), isEmpty);
    expect(errors(r'{tags: [$s]}'), [
      'Field "id", of type Int!, cannot be null.',
    ]);
    expect(errors(r'{id: null, tags: [$s, null]}'), [
      'Field "id", of type Int!, cannot be null.',
      'An item of "tags" cannot be null.',
    ]);
    expect(errors(r'[{id: $x}, {id: $x, a: 1, b: 2}]'), hasLength(2));
  });

  test('literals with variables can be of any type that takes them', () async {
    var graphQL = GraphQL(
      graphQLSchema(
        queryType: objectType(
          'Query',
          fields: [
            field(
              'echo',
              graphQLString,
              inputs: [
                GraphQLFieldInput('csv', _Csv()),
                GraphQLFieldInput('open', _OpenInput('Open')),
              ],
              resolve: (_, args) => '${args['csv'] ?? args['open']}',
            ),
          ],
        ),
      ),
    );
    for (var (text, result) in [
      (r'query ($x: String) { echo(csv: [$x, "b"]) }', 'a,b'),
      (r'query ($x: String) { echo(open: {any: $x}) }', '{any: a}'),
    ]) {
      expect(await graphQL.parseAndExecute(text, variableValues: {'x': 'a'}), {
        'echo': result,
      }, reason: text);
    }
  });

  test('a subscription must have one root field', () async {
    Stream<Map<String, dynamic>> events(String name) => Stream.value({name: 1});
    var graphQL = GraphQL(
      graphQLSchema(
        queryType: user,
        subscriptionType: objectType(
          'Subscription',
          fields: [
            for (var name in ['a', 'b'])
              field<dynamic, dynamic>(
                name,
                graphQLInt,
                resolve: (_, _) {
                  calls.add(name);
                  return events(name);
                },
              ),
          ],
        ),
      ),
    );
    Future<void> check(
      String selection, {
      required bool isValid,
      bool runs = true,
      Map<String, dynamic> variables = const {},
    }) async {
      var text = 'subscription (\$x: Boolean = true) $selection';
      expect(
        graphQL.validateDocument(Parser(scan(text)).parseDocument()),
        isValid ? isEmpty : hasLength(1),
        reason: text,
      );
      var result = graphQL.parseAndExecute(text, variableValues: variables);
      if (isValid && runs) {
        expect(await result, isA<Stream>(), reason: text);
      } else {
        await expectLater(result, throwsA(isA<GraphQLException>()));
      }
    }

    for (var selection in [
      '{ a b }',
      '{ __typename }',
      '{ x: __typename }',
      '{ a __typename }',
      '{ a: a b: a }',
      '{ a ... { b } }',
      '{ a @skip(if: true) }',
      r'{ a b c: a @skip(if: $x) }',
    ]) {
      await check(selection, isValid: false);
    }
    await check('{ ...F } fragment F on Subscription { a b }', isValid: false);
    expect(calls, isEmpty);

    for (var selection in [
      '{ a }',
      '{ a a }',
      '{ a ... on Subscription { a } }',
      '{ a b @skip(if: true) }',
      '{ a b @include(if: false) }',
      r'{ a b @skip(if: $x) }',
      r'{ a @include(if: $x) b @skip(if: $x) }',
    ]) {
      await check(selection, isValid: true);
    }
    // Only known once it runs.
    await check(
      r'{ a b @skip(if: $x) }',
      isValid: true,
      runs: false,
      variables: {'x': false},
    );
  });
}

/// A string that is also given as the list of its parts.
class _Csv extends GraphQLStringType {
  @override
  ValidationResult<String> validate(String key, input) => super.validate(
    key,
    input is List && !input.contains(null) ? input.join(',') : input,
  );
}

/// An input object that takes any field.
class _OpenInput extends GraphQLInputObjectType {
  _OpenInput(super.name);

  @override
  ValidationResult<Map<String, dynamic>> validate(String key, input) =>
      ValidationResult.ok((input as Map).cast());

  @override
  Map<String, dynamic> deserialize(Map serialized) => serialized.cast();
}

class _Fragile extends GraphQLScalarType<String, String> {
  @override
  String get name => 'Fragile';

  @override
  String get description => 'Fails to convert.';

  @override
  String serialize(String value) => value;

  @override
  String deserialize(String serialized) => throw FormatException('Fragile');

  @override
  ValidationResult<String> validate(String key, input) =>
      ValidationResult.ok('$input');

  @override
  GraphQLType<String, String> coerceToInputObject() => this;
}

class _DateTime extends _Fragile {
  @override
  String get name => 'DateTime';

  @override
  String deserialize(String serialized) => 'mine $serialized';
}
