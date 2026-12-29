import 'package:graphql_schema2/graphql_schema2.dart';
import 'package:test/test.dart';

import '../example/main.dart';
import 'common.dart';

/// Types generated of a `@graphQLInputClass`.
void main() {
  const timeout = Timeout(Duration(minutes: 3));

  group('the example', () {
    CreateTodo read(Map<String, dynamic> input) {
      var result = createTodoGraphQLType.validate('data', input);
      expect(result.errors, isEmpty);
      return createTodoFromInput(
        createTodoGraphQLType.deserialize(result.value!),
      );
    }

    test('is created from an argument', () {
      var todo = read({
        'text': 'a',
        'priority': 'high',
        'tags': ['x', 'y'],
        'due': '2026-01-02T00:00:00.000Z',
        'hours': 2,
        'subtasks': [
          {'text': 'b'},
        ],
      });
      expect(todo.text, 'a');
      expect(todo.priority, Priority.high);
      expect(todo.tags, ['x', 'y']);
      expect(todo.due, DateTime.utc(2026, 1, 2));
      expect(todo.hours, 2.0);
      expect(todo.subtasks!.single.text, 'b');
      expect(todo.subtasks!.single.priority, Priority.low);
    });

    test('takes the defaults of the constructor', () {
      for (var todo in [
        read({'text': 'a', 'due': null}),
        createTodoFromInput({'text': 'a'}),
      ]) {
        expect(todo.priority, Priority.low);
        expect(todo.tags, isEmpty);
        expect(todo.due, isNull);
        expect(todo.subtasks, isNull);
      }
    });

    test('rejects invalid input', () {
      for (var input in <Map<String, dynamic>>[
        {},
        {'text': null},
        {'text': 'a', 'priority': null},
        {'text': 'a', 'priority': 'none'},
        {
          'text': 'a',
          'tags': [null],
        },
        {'text': 'a', 'other': 1},
      ]) {
        expect(
          createTodoGraphQLType.validate('data', input).successful,
          isFalse,
          reason: '$input',
        );
      }
    });

    test('takes only whole numbers for an int of type Float', () {
      expect(read({'text': 'a', 'size': 5000000000}).size, 5000000000);
      expect(
        () => read({'text': 'a', 'size': 5.9}),
        throwsA(
          isA<GraphQLException>().having(
            (e) => e.errors.single.message,
            'message',
            'Expected "size" to be a whole number.',
          ),
        ),
      );
    });

    test('is documented', () {
      expect(
        createTodoGraphQLType.description,
        'The data to create a [TodoItem] with.',
      );
      var fields = {
        for (var field in createTodoGraphQLType.inputFields) field.name: field,
      };
      expect(fields['text']!.description, 'What is to be done.');
      expect(fields['priority']!.defaultValue, 'low');
    });
  });

  test('reads every kind of parameter, and compiles', () async {
    const others = {
      'o.dart': '''
import 'package:graphql_schema2/graphql_schema2.dart';

enum Size { s, m }

@graphQLInputClass
class Inner {
  final int n;
  const Inner(this.n);
}

final GraphQLInputObjectType innerGraphQLType = inputObjectType('Inner');
Inner innerFromInput(Map<String, dynamic> input) => Inner(1);
GraphQLType sizeType() => graphQLString;
''',
    };
    const imports = "import 'o.dart' as o;";
    const source = r'''
@graphQLClass
enum Color { red, green }

const limit = 10;

class Base {
  /// Of the base.
  final String title;
  final int? count;
  Base(this.title, {this.count = limit});
}

@graphQLInputClass
class Everything extends Base {
  final String _secret;
  final String a$b;
  @GraphQLDocumentation(typeName: #graphQLId, description: 'Its id.')
  final String id;
  @GraphQLDocumentation(type: o.sizeType)
  final o.Size? size;
  final Set<int?> set;
  final List<List<double>>? grid;
  final Iterable<Color> colors;
  final o.Inner inner;
  final o.Inner? maybe;
  final List<o.Inner> inners;
  @exclude
  final String? user;
  String? notAParameter;

  Everything(
    super.title,
    this._secret, {
    super.count,
    this.a$b = r'$5',
    required this.id,
    this.size,
    this.set = const {1},
    this.grid,
    this.colors = const [Color.red],
    this.inner = const o.Inner(limit),
    this.maybe,
    required this.inners,
    this.user,
  });

  String get secret => _secret;
}
''';
    var generated = await generate(source, others: others, imports: imports);
    var code = generated.replaceAll(RegExp(r'\s+'), ' ');
    for (var part in [
      "description: 'Of the base.'",
      "'count', graphQLInt, defaultValue: 10",
      "'secret', graphQLString.nonNullable()",
      r"'a\$b', graphQLString.nonNullable(), defaultValue: '\$5'",
      "'id', graphQLId.nonNullable(), description: 'Its id.'",
      "'size', o.sizeType()",
      // The schema cannot tell these defaults, so they can be omitted.
      "'set', listOf(graphQLInt))",
      "'inner', o.innerGraphQLType)",
      "listOf(listOf(graphQLFloat.nonNullable()).nonNullable())",
      "defaultValue: const <String>['red']",
      "listOf(o.innerGraphQLType.nonNullable()).nonNullable()",
      'const <Color>[Color.red]',
      'const o.Inner(limit)',
      'o.innerFromInput(',
      'o.Size.values.byName(',
    ]) {
      expect(code, contains(part));
    }
    expect(code, isNot(contains("'user'")));
    expect(code, isNot(contains('notAParameter')));
    expect(
      await compileErrors(source, others: others, imports: imports),
      isEmpty,
    );
  }, timeout: timeout);

  test('leaves out excluded positional parameters', () async {
    const source = '''
@graphQLInputClass
class Item {
  final String name;
  @SerializableField(exclude: true)
  final int owner;
  final int? n;
  Item(this.name, [this.owner = 3, this.n]);
}
''';
    var code = await generate(source);
    expect(code, isNot(contains("'owner'")));
    expect(code.replaceAll(RegExp(r'\s+'), ' '), contains('as String, 3,'));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('gives defaults that fit their GraphQL type', () async {
    const source = r'''
enum Size { s, m }
@graphQLClass
enum P {
  low, high;
  static const normal = low;
}
const fallback = P.high;
final sizeType = enumType<Size>('Size', {'S': Size.s, 'M': Size.m});
final sizesType = listOf(sizeType.nonNullable());

@graphQLClass
class Out {}

@graphQLInputClass
class A {
  @GraphQLDocumentation(typeName: #graphQLFloat)
  final int number;
  @GraphQLDocumentation(typeName: #graphQLId)
  final String id;
  @GraphQLDocumentation(typeName: #sizesType)
  final List<Size> sizes;
  @GraphQLDocumentation(typeName: #graphQLString)
  final dynamic meta;
  final P first;
  final P second;
  final String eol;
  final Object? hidden;
  A({
    this.number = 5,
    this.id = 'x',
    this.sizes = const [],
    this.meta,
    this.first = fallback,
    this.second = P.normal,
    this.eol = '\r\n',
    @exclude this.hidden,
  });
}
''';
    var code = (await generate(source)).replaceAll(RegExp(r'\s+'), ' ');
    for (var part in [
      // An int is no value of a Float, nor a string one of this enum.
      "inputField('number', graphQLFloat)",
      "inputField('sizes', sizesType)",
      "inputField('id', graphQLId.nonNullable(), defaultValue: 'x')",
      "inputField('meta', graphQLString)",
      "'first', pGraphQLType.nonNullable(), defaultValue: 'high'",
      "'second', pGraphQLType.nonNullable(), defaultValue: 'low'",
      "switch (input['number'])",
      'null ? P.high :',
      'null ? P.low :',
      r"defaultValue: '\r\n'",
    ]) {
      expect(code, contains(part));
    }
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('leaves out excluded fields, however they are set', () async {
    const source = '''
class Base {
  @exclude
  final String? owner;
  Base(this.owner);
}

@graphQLInputClass
class A {
  final String t;
  @exclude
  final String? _owner;
  A(this.t, {String? owner}) : _owner = owner;
  String? get owner => _owner;
}

@graphQLInputClass
class B extends Base {
  final String t;
  B(this.t, {String? owner}) : super(owner);
}

@graphQLInputClass
class C {
  final String t;
  @exclude
  final String? owner;
  C._(this.t, this.owner);
  factory C(String t, {String? owner}) => C._(t, owner);
}

@graphQLInputClass
class D {
  final String t;
  @exclude
  final String? owner;
  D(this.t, {@exclude String? by}) : owner = by;
}

@graphQLInputClass
abstract class E {
  factory E(String t, {String? by}) = _E;
}

class _E implements E {
  final String t;
  @exclude
  final String? by;
  _E(this.t, {this.by});
}
''';
    var code = await generate(source);
    expect("inputField('t'".allMatches(code), hasLength(5));
    expect(code, isNot(contains("'owner'")));
    expect(code, isNot(contains("'by'")));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('reads the defaults of a redirecting factory', () async {
    const source = '''
@graphQLInputClass
abstract class A {
  factory A(int? a, {int n, String? s}) = _A;
}

class _A implements A {
  final int? a;
  final int n;
  final String? s;
  _A(this.a, {this.n = 3, this.s});
}
''';
    var code = await generate(source);
    expect(code, contains("graphQLInt.nonNullable(), defaultValue: 3"));
    expect(code, contains("input['n'] == null ? 3 : input['n'] as int"));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('takes the type and description of a field from either', () async {
    const source = '''
@graphQLInputClass
class A {
  @GraphQLDocumentation(typeName: #graphQLId, description: 'Of the field')
  final String id;
  A(@GraphQLDocumentation(description: 'The id') this.id);
}
''';
    var code = (await generate(source)).replaceAll(RegExp(r'\s+'), ' ');
    expect(
      code,
      contains("'id', graphQLId.nonNullable(), description: 'The id'"),
    );
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('leaves integers of more than 32 bits out of the schema', () async {
    const source = '''
@graphQLInputClass
class A {
  final int n;
  final List<int> list;
  final int most;
  A({
    this.n = 5000000000,
    this.list = const [-2147483649],
    this.most = 2147483647,
  });
}
''';
    var code = (await generate(source)).replaceAll(RegExp(r'\s+'), ' ');
    expect(code, contains("inputField('n', graphQLInt)"));
    expect(
      code,
      contains("inputField('list', listOf(graphQLInt.nonNullable()))"),
    );
    expect(code, contains('defaultValue: 2147483647'));
    expect(code, contains('? 5000000000 :'));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('takes the values of an explicit type as they are', () async {
    const source = '''
enum Size { s, m }

@graphQLInputClass
class B {
  final int n;
  B(this.n);
}
GraphQLType<B, String> bType() => throw '';
GraphQLType<int, int> longType() => throw '';

@graphQLInputClass
class A {
  @GraphQLDocumentation(type: bType)
  final B b;
  @GraphQLDocumentation(type: bType)
  final B? maybe;
  @GraphQLDocumentation(typeName: #graphQLString)
  final Size size;
  @GraphQLDocumentation(type: longType)
  final int long;
  A(this.b, this.maybe, this.size, this.long);
}
''';
    var code = (await generate(source)).replaceAll(RegExp(r'\s+'), ' ');
    expect(code, contains("input['b'] is B ? input['b'] as B : bFromInput("));
    expect(code, contains("input['long'] as int"));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('compiles with constants and imports named as its variables', () async {
    const others = {
      'item.dart': '''
import 'package:graphql_schema2/graphql_schema2.dart';
@graphQLClass
enum Size { s, m }
final GraphQLEnumType<String> sizeGraphQLType =
    enumTypeFromStrings('Size', ['s', 'm']);
''',
    };
    const imports = "import 'item.dart' as item;";
    const source = '''
class I {
  final int n;
  const I(this.n);
}
const input = 4;
GraphQLType<I, String> iType() => throw '';

@graphQLInputClass
class A {
  @GraphQLDocumentation(type: iType)
  final I i;
  final List<item.Size> sizes;
  A({this.i = const I(input), required this.sizes});
}
''';
    expect(
      await compileErrors(source, others: others, imports: imports),
      isEmpty,
    );
  }, timeout: timeout);

  test('copies a default that names static members in full', () async {
    const source = '''
class Inner {
  final int n;
  const Inner(this.n);
  static const zero = Inner(0);
}
GraphQLType<Inner, Inner> innerType() => throw '';

@graphQLInputClass
class A {
  static const fallback = Inner(1);
  @GraphQLDocumentation(type: innerType)
  final Inner a;
  @GraphQLDocumentation(type: innerType)
  final Inner b;
  A({this.a = A.fallback, this.b = Inner.zero});
}
''';
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  group('tells what is wrong with', () {
    for (var (what, source, message) in [
      (
        'a class for output too',
        '@graphQLClass @graphQLInputClass class A { A(int n); }',
        'cannot be both',
      ),
      (
        'a class without an unnamed constructor',
        '@graphQLInputClass class A { A.of(int n); }',
        'needs an unnamed constructor',
      ),
      (
        'an abstract class',
        '@graphQLInputClass abstract class A { A(int n); }',
        'needs an unnamed constructor',
      ),
      (
        'a constructor without parameters',
        '@graphQLInputClass class A { int? n; }',
        'needs a parameter for each field',
      ),
      (
        'a type parameter',
        '@graphQLInputClass class A<T> { A(T n); }',
        'cannot have type parameters',
      ),
      (
        'a parameter of an output type',
        '@graphQLClass class B {} @graphQLInputClass class A { A(B b); }',
        'which is a @graphQLClass, for output',
      ),
      (
        'a parameter of an unknown type',
        '@graphQLInputClass class A { A(Uri uri); }',
        'cannot be inferred',
      ),
      (
        'a required parameter that is excluded',
        '@graphQLInputClass class A { A(int n, @exclude int b); }',
        'must be optional',
      ),
      (
        'a default that uses a static member without its class',
        'class B { const B(int n); } GraphQLType t() => graphQLString; '
            '@graphQLInputClass class A { static const b = B(1); '
            'A({@GraphQLDocumentation(type: t) B x = b}); }',
        'must be written as "A.b"',
      ),
      (
        'a parameter that may set an excluded field',
        '@graphQLInputClass class A { @exclude final String? owner; '
            'A({String? by}) : owner = by; }',
        'may set the excluded field "owner"',
      ),
      (
        'two parameters of one name',
        '@graphQLInputClass class A { final int _x; final int x; '
            'A(this._x, this.x); }',
        'several parameters for the field "x"',
      ),
      (
        'a default value that cannot be read',
        '@graphQLInputClass class A { external factory A({int n}); }',
        'default value cannot be read',
      ),
      (
        'an enum',
        '@graphQLInputClass enum A { a }',
        'only supported on classes',
      ),
    ]) {
      test(what, () async {
        var errors = <String>[];
        await generate(source, expectedErrors: errors);
        expect(errors.join('\n'), contains(message));
      }, timeout: timeout);
    }
  });
}
