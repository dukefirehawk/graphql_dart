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
      "(input['number'] as num).toInt()",
      'null ? P.high :',
      'null ? P.low :',
      r"defaultValue: '\r\n'",
    ]) {
      expect(code, contains(part));
    }
    expect(await compileErrors(source), isEmpty);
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
