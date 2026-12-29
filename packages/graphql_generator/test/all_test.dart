import 'package:test/test.dart';

import 'common.dart';

void main() {
  const timeout = Timeout(Duration(minutes: 3));

  test('generates a resolver for each field, which compiles', () async {
    const source = '''
@graphQLClass
class Item {
  String? name;
}
''';
    var code = await generate(source);
    expect(code, contains('obj is Item'));
    expect(code, contains('isTypeOf: instanceOf<Item>(),'));
    expect(code, contains('? obj.name'));
    expect(code, contains(': obj == null'));
    expect(code, contains('throw GraphQLException.fromMessage('));
    expect(
      code,
      contains(
        r'"name" of "Item" from a value of type ${obj.runtimeType}: '
        'expected a Map or an instance of Item.',
      ),
    );
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test(r'compiles names and doc comments with a $', () async {
    const source = r'''
@graphQLClass
class Item$ {
  /// Costs $5.
  String? a$b;
}
''';
    var code = await generate(source);
    expect(code, contains(r"'a\$b'"));
    expect(code, contains(r'instance of Item\$.'));
    expect(code, contains(r"'Costs \$5.'"));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('keeps the backslashes and blank lines of a doc comment', () async {
    const source = r'''
@graphQLClass
class Item {
  /// Matches \d+, not \u.
  ///
  /// It's a code.
  String? code;
}
''';
    var code = await generate(source);
    expect(code, contains(r"'Matches \\d+, not \\u.\n\nIt\'s a code.'"));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('names the generated class of a model in its error', () async {
    var code = await generate('''
@serializable
@graphQLClass
abstract class _Account {
  String? get name;
}
''');
    expect(code, contains('obj is _Account'));
    expect(code, contains('instance of Account.'));
  }, timeout: timeout);

  test('leaves out static and private fields, and compiles', () async {
    const source = '''
@graphQLClass
class Item extends Base {
  static const tableName = 'items';
  String? _hidden;
  String? name;
}
''';
    var others = {'base.dart': 'class Base { String? _secret; }'};
    const imports = "import 'base.dart';";
    var code = await generate(source, others: others, imports: imports);
    expect(code, contains("'name'"));
    expect(code, isNot(contains('tableName')));
    expect(code, isNot(contains('_hidden')));
    expect(code, isNot(contains('_secret')));
    expect(
      await compileErrors(source, others: others, imports: imports),
      isEmpty,
    );
  }, timeout: timeout);

  group('leaves out fields the serializer excludes', () {
    test('as abstract getters of a model', () async {
      var code = await generate('''
@serializable
@graphQLClass
abstract class AccountEntity {
  String? get name;

  @SerializableField(exclude: true)
  String? get passwordHash;
}
''');
      expect(code, contains("'name'"));
      expect(code, isNot(contains('password')));
    }, timeout: timeout);

    test('as final fields', () async {
      const source = '''
@graphQLClass
class User {
  final String name;

  @SerializableField(exclude: true)
  final String passwordHash;

  @exclude
  final String? token;

  @SerializableField(exclude: true, canSerialize: true)
  final String? shown;

  User(this.name, this.passwordHash, this.token, this.shown);
}
''';
      var code = await generate(source);
      expect(code, contains("'name'"));
      expect(code, contains("'shown'"));
      expect(code, isNot(contains('password')));
      expect(code, isNot(contains('token')));
      expect(await compileErrors(source), isEmpty);
    }, timeout: timeout);
  });

  test('gives an enum value as it is, for the enum type to name', () async {
    const source = '''
enum Color { red, green }

final colorType = enumType<Color>('Color', {
  'RED': Color.red,
  'GREEN': Color.green,
});

@graphQLClass
class Item {
  @GraphQLDocumentation(typeName: #colorType)
  Color? color;
}
''';
    var code = await generate(source);
    expect(code, contains('? obj.color\n'));
    expect(code, isNot(contains('obj.color.name')));
    expect(code, isNot(contains('obj.color?.name')));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('an enum type takes the indexes of its values', () async {
    const source = '''
@graphQLClass
enum Color { red, green }
''';
    expect(await generate(source), contains('inDeclarationOrder: true'));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('documents and deprecates enum values', () async {
    const source = r'''
@graphQLClass
enum Status {
  /// In $use.
  active,

  @Deprecated('Use active')
  old,

  @GraphQLDocumentation(description: 'Nobody knows.')
  unknown,
  plain;

  static const Status first = active;
}
''';
    var code = await generate(source);
    expect(code, contains(r"description: 'In \$use.'"));
    expect(code, contains("deprecationReason: 'Use active'"));
    expect(code, contains("description: 'Nobody knows.'"));
    expect(code, contains("GraphQLEnumValue('plain', 'plain')"));
    expect(code, contains('inDeclarationOrder: true'));
    expect(code, isNot(contains("'first'")));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('takes the type that the type callback returns', () async {
    const source = '''
GraphQLType jsonType() => graphQLString;

class Types {
  static GraphQLType id() => graphQLId;
}

@graphQLClass
class Item {
  @GraphQLDocumentation(type: jsonType)
  Object? data;

  @GraphQLDocumentation(type: Types.id)
  String? key;
}
''';
    var code = await generate(source);
    expect(code, contains('jsonType()'));
    expect(code, contains('Types.id()'));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('links a type to the interfaces of its superclasses', () async {
    const source = '''
@graphQLClass
abstract class Node {
  String? id;
}

@graphQLClass
abstract class Animal implements Node {
  String? name;
}

class Base implements Node {
  @override
  String? id;
}

@graphQLClass
class Dog extends Animal {
  @override
  String? id;
}

@graphQLClass
class Puppy extends Dog {}

@graphQLClass
class Item extends Base {}
''';
    var code = (await generate(source)).replaceAll(RegExp(r'\s'), '');
    String interfacesOf(String name) =>
        RegExp("objectType\\('$name'.*?interfaces:\\[(.*?)\\]")
            .firstMatch(code)!
            .group(1)!
            .replaceAll(RegExp(r',$'), '');
    expect(interfacesOf('Animal'), 'nodeGraphQLType');
    expect(interfacesOf('Dog'), 'animalGraphQLType');
    expect(interfacesOf('Puppy'), 'animalGraphQLType');
    expect(interfacesOf('Item'), 'nodeGraphQLType');
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('models can refer to themselves and to each other', () async {
    const source = '''
@graphQLClass
class User {
  List<User>? friends;
  List<Post>? posts;
}

@graphQLClass
class Post {
  User? author;
}
''';
    var code = await generate(source);
    // Created after the variable is set: otherwise it would read itself.
    expect(code, contains('lazyFields: () => ['));
    expect(code, contains('listOf(userGraphQLType)'));
    expect(code, isNot(contains(' fields: [')));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('uses the type of the nearest annotated superclass', () async {
    const source = '''
@graphQLClass
class Animal {
  String? name;
}

class Dog extends Animal {}

@graphQLClass
class Home {
  Dog? pet;
  List<Dog>? pets;
}

@graphQLClass
class Robo implements Dog {
  @override
  String? name;
}
''';
    var code = (await generate(source)).replaceAll(RegExp(r'\s'), '');
    expect(code, contains("'pet',animalGraphQLType"));
    expect(code, contains("'pets',listOf(animalGraphQLType)"));
    expect(code, contains('interfaces:[animalGraphQLType]'));
    expect(await compileErrors(source), isEmpty);
  }, timeout: timeout);

  test('keeps the prefix of an import', () async {
    const others = {
      'o.dart': '''
import 'package:graphql_schema2/graphql_schema2.dart';

GraphQLType myType() => graphQLString;

class Types {
  static GraphQLType id() => graphQLId;
}

@graphQLClass
class Other {}

final GraphQLObjectType otherGraphQLType = objectType('Other');
''',
    };
    const source = '''
@graphQLClass
class Item {
  @GraphQLDocumentation(type: o.myType)
  String? a;

  @GraphQLDocumentation(type: o.Types.id)
  String? b;

  o.Other? other;
}
''';
    const imports = "import 'o.dart' as o;";
    var code = await generate(source, others: others, imports: imports);
    expect(code, contains('o.myType()'));
    expect(code, contains('o.Types.id()'));
    expect(code, contains('o.otherGraphQLType'));
    expect(
      await compileErrors(source, others: others, imports: imports),
      isEmpty,
    );
  }, timeout: timeout);
}
