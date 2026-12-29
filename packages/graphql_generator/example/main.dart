import 'package:graphql_schema2/graphql_schema2.dart';
part 'main.g.dart';

@graphQLClass
class TodoItem {
  @GraphQLDocumentation(typeName: #graphQLId)
  String? id;

  String? text;

  @GraphQLDocumentation(description: 'Whether this item is complete.')
  bool? isComplete;
}

@graphQLClass
enum Priority { low, high }

/// The data to create a [TodoItem] with.
@graphQLInputClass
class CreateTodo {
  /// What is to be done.
  final String text;

  final Priority priority;
  final List<String> tags;
  final DateTime? due;
  final double? hours;

  /// In bytes, which can need more than the 32 bits of an `Int`.
  @GraphQLDocumentation(typeName: #graphQLFloat)
  final int? size;

  final List<CreateTodo>? subtasks;

  CreateTodo({
    required this.text,
    this.priority = Priority.low,
    this.tags = const [],
    this.due,
    this.hours,
    this.size,
    this.subtasks,
  });
}

void main() {
  print(todoItemGraphQLType.fields.map((f) => f.name));

  // What a resolver does with an argument of type createTodoGraphQLType.
  var todo = createTodoFromInput({'text': 'Clean your room!'});
  print('${todo.text} (${todo.priority.name})');
}
