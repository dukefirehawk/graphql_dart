// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'main.dart';

// **************************************************************************
// _GraphQLGenerator
// **************************************************************************

/// Auto-generated from [TodoItem].
final GraphQLObjectType todoItemGraphQLType = objectType(
  'TodoItem',
  isInterface: false,
  isTypeOf: instanceOf<TodoItem>(),
  interfaces: [],
  lazyFields: () => [
    field<dynamic, dynamic>(
      'id',
      graphQLId,
      resolve: (obj, _) => obj is TodoItem
          ? obj.id
          : obj == null || obj is Map
          ? null
          : throw GraphQLException.fromMessage(
              'Cannot resolve field "id" of "TodoItem" from a value of type ${obj.runtimeType}: expected a Map or an instance of TodoItem.',
            ),
    ),
    field<dynamic, dynamic>(
      'text',
      graphQLString,
      resolve: (obj, _) => obj is TodoItem
          ? obj.text
          : obj == null || obj is Map
          ? null
          : throw GraphQLException.fromMessage(
              'Cannot resolve field "text" of "TodoItem" from a value of type ${obj.runtimeType}: expected a Map or an instance of TodoItem.',
            ),
    ),
    field<dynamic, dynamic>(
      'isComplete',
      graphQLBoolean,
      description: 'Whether this item is complete.',
      resolve: (obj, _) => obj is TodoItem
          ? obj.isComplete
          : obj == null || obj is Map
          ? null
          : throw GraphQLException.fromMessage(
              'Cannot resolve field "isComplete" of "TodoItem" from a value of type ${obj.runtimeType}: expected a Map or an instance of TodoItem.',
            ),
    ),
  ],
);

/// Auto-generated from [Priority].
final GraphQLEnumType<String> priorityGraphQLType = enumTypeFromStrings(
  'Priority',
  const ['low', 'high'],
  inDeclarationOrder: true,
);

// **************************************************************************
// _GraphQLInputGenerator
// **************************************************************************

/// Auto-generated from [CreateTodo].
final GraphQLInputObjectType createTodoGraphQLType = inputObjectType(
  'CreateTodo',
  description: 'The data to create a [TodoItem] with.',
  lazyInputFields: () => [
    inputField(
      'text',
      graphQLString.nonNullable(),
      description: 'What is to be done.',
    ),
    inputField(
      'priority',
      priorityGraphQLType.nonNullable(),
      defaultValue: 'low',
    ),
    inputField(
      'tags',
      listOf(graphQLString.nonNullable()).nonNullable(),
      defaultValue: const <String>[],
    ),
    inputField('due', graphQLDate),
    inputField('hours', graphQLFloat),
    inputField(
      'size',
      graphQLFloat,
      description:
          'In bytes, which can need more than the 32 bits of an `Int`.',
    ),
    inputField('subtasks', listOf(createTodoGraphQLType.nonNullable())),
  ],
);

/// Creates a [CreateTodo] from [input], an argument of type [createTodoGraphQLType].
CreateTodo createTodoFromInput(Map<String, dynamic> input) => CreateTodo(
  text: input['text'] as String,
  priority: input['priority'] == null
      ? Priority.low
      : Priority.values.byName(input['priority'] as String),
  tags: input['tags'] == null
      ? const <String>[]
      : [for (final item in input['tags'] as Iterable) item as String],
  due: input['due'] as DateTime?,
  hours: input['hours'] == null ? null : (input['hours'] as num).toDouble(),
  size: input['size'] == null
      ? null
      : switch (input['size']) {
          final num number when number.isFinite && number == number.toInt() =>
            number.toInt(),
          _ => throw GraphQLException.fromMessage(
            'Expected "size" to be a whole number.',
          ),
        },
  subtasks: input['subtasks'] == null
      ? null
      : [
          for (final item in input['subtasks'] as Iterable)
            createTodoFromInput(item as Map<String, dynamic>),
        ],
);
