part of 'graphql_generator.dart';

const _graphQLInputClass = TypeChecker.typeNamed(GraphQLInputClass);

/// Generates the input type of a class, whose fields are the parameters of its
/// constructor, and a function that creates the class from an argument.
///
/// Only those parameters, so that other fields of the class, such as one that
/// the server sets, are not open to clients.
class _GraphQLInputGenerator extends GeneratorForAnnotation<GraphQLInputClass> {
  @override
  String generateForAnnotatedElement(
    Element element,
    ConstantReader annotation,
    BuildStep buildStep,
  ) {
    Never fail(String message) =>
        throw InvalidGenerationSourceError(message, element: element);

    if (element is! ClassElement) {
      fail('@graphQLInputClass is only supported on classes.');
    }
    var name = element.displayName;
    if (_graphQLClassTypeChecker.hasAnnotationOf(element)) {
      fail(
        '"$name" cannot be both a @graphQLClass and a @graphQLInputClass: '
        'GraphQL needs a type of another name for input.',
      );
    }
    if (element.typeParameters.isNotEmpty) {
      fail('"$name", a @graphQLInputClass, cannot have type parameters.');
    }
    var constructor = element.unnamedConstructor;
    if (constructor == null || (element.isAbstract && !constructor.isFactory)) {
      fail(
        '"$name", a @graphQLInputClass, needs an unnamed constructor to be '
        'created with.',
      );
    }

    var fields = <Expression>[];
    var arguments = <String>[];
    for (var parameter in constructor.formalParameters) {
      var input = _InputParameter(element, parameter);
      var argument = input.isExcluded ? input.excludedArgument : input.argument;
      if (!input.isExcluded) fields.add(input.field);
      if (argument == null) continue;
      arguments.add(
        parameter.isNamed ? '${parameter.displayName}: $argument' : argument,
      );
    }
    if (fields.isEmpty) {
      fail(
        'The constructor of "$name", a @graphQLInputClass, needs a parameter '
        'for each field of the input.',
      );
    }

    var named = <String, Expression>{};
    _applyDescription(named, element, element.documentationComment);
    // Lazily, as input types can refer to themselves, and to each other.
    named['lazyInputFields'] = Method(
      (b) => b
        ..lambda = true
        ..body = literalList(fields).code,
    ).closure;

    var variable = ReCase(name).camelCase;
    var library = Library(
      (b) => b.body.addAll([
        Field(
          (b) => b
            ..name = '${variable}GraphQLType'
            ..docs.add('/// Auto-generated from [$name].')
            ..type = refer('GraphQLInputObjectType')
            ..modifier = FieldModifier.final$
            ..assignment = refer('inputObjectType')
                .call([literalString2(name)], named)
                .code,
        ),
        Method(
          (b) => b
            ..name = '${variable}FromInput'
            ..docs.addAll([
              '/// Creates a [$name] from [input], an argument of type '
                  '[${variable}GraphQLType].',
            ])
            ..returns = refer(name)
            ..requiredParameters.add(
              Parameter(
                (b) => b
                  ..name = 'input'
                  ..type = refer('Map<String, dynamic>'),
              ),
            )
            ..lambda = true
            ..body = Code('$name(${arguments.join(', ')})'),
        ),
      ]),
    );
    return library.accept(DartEmitter()).toString();
  }
}

/// A parameter of the constructor of [clazz], as a field of its input type.
class _InputParameter {
  _InputParameter(this.clazz, this.parameter)
    : _sources = [parameter, ..._fieldOf(clazz, parameter)];

  final ClassElement clazz;
  final FormalParameterElement parameter;

  /// Where annotations and doc comments are: the parameter, and its field.
  final List<Element> _sources;

  /// The field that [parameter] sets, also that of a superclass, and its getter.
  static List<Element> _fieldOf(
    ClassElement clazz,
    FormalParameterElement parameter,
  ) {
    FormalParameterElement? declared = parameter;
    while (declared is SuperFormalParameterElement) {
      declared = declared.superConstructorParameter;
    }
    var field = declared is FieldFormalParameterElement
        ? declared.field
        : clazz.getField(parameter.displayName);
    return [?field, ?field?.getter];
  }

  DartType get _type => parameter.type;

  bool get _isNullable =>
      _type is DynamicType ||
      _type.nullabilitySuffix == NullabilitySuffix.question;

  /// The name in GraphQL, which has no use for the `_` of a private field.
  String get name => parameter.displayName.replaceFirst(RegExp('^_+'), '');

  late final Element _annotated = _sources.firstWhere(
    _graphQLDoc.hasAnnotationOf,
    orElse: () => parameter,
  );

  late final Expression? _explicit = _explicitType(
    clazz,
    parameter,
    _annotated,
  );

  Never _fail(String message) => throw InvalidGenerationSourceError(
    'The parameter "${parameter.displayName}" of "${clazz.displayName}", a '
    '@graphQLInputClass, $message',
    element: parameter,
  );

  bool get isExcluded => _hasExclusion(_sources, unless: 'canDeserialize');

  /// What an excluded parameter is given; `null` to leave it out.
  String? get excludedArgument {
    if (parameter.isRequired) {
      _fail('is excluded, so it must be optional.');
    }
    // One before others cannot be left out.
    return parameter.isNamed ? null : _defaultCode ?? 'null';
  }

  /// The default of the parameter, if it is not `null`.
  late final DartObject? _default = () {
    FormalParameterElement? declared = parameter;
    if (!parameter.hasDefaultValue) return null;
    var value = declared.computeConstantValue();
    while (value == null && declared is SuperFormalParameterElement) {
      declared = declared.superConstructorParameter;
      value = declared?.computeConstantValue();
    }
    return value == null || value.isNull ? null : value;
  }();

  /// The code of [_default] in the library of [clazz]; `null` without one.
  late final String? _defaultCode = () {
    var value = _default;
    if (value == null) return null;
    var literal = _literalOf(
      value,
      _typeCode,
      (type, name) => '${_typeCode(type)}.$name',
    );
    if (literal != null) return literal;

    FormalParameterElement? declared = parameter;
    while (declared is SuperFormalParameterElement &&
        declared.superConstructorParameter?.defaultValueCode ==
            declared.defaultValueCode) {
      declared = declared.superConstructorParameter;
    }
    if (declared?.library != clazz.library) {
      _fail(
        'needs a default value of its own, as that of its superclass '
        'cannot be read in this library.',
      );
    }
    // The function is not within the class, whose static members it must name.
    var owner = declared!.enclosingElement?.enclosingElement;
    declared.constantInitializer?.accept(
      _StaticNames(owner, (name) {
        var qualified = '${owner!.displayName}.$name';
        _fail(
          'has a default value that uses "$name", which must be written as '
          '"$qualified".',
        );
      }),
    );
    return declared.defaultValueCode;
  }();

  /// The Dart type of the values of the type that `@GraphQLDocumentation` sets;
  /// `null` if it is not known, as that of a type still to be generated.
  late final DartType? _explicitValueType = () {
    var reader = ConstantReader(_graphQLDoc.firstAnnotationOf(_annotated));
    var name = reader.peek('typeName')?.objectValue.toSymbolValue();
    DartType? type;
    if (name != null) {
      var parts = name.split('.');
      var scope = clazz.library.firstFragment.scope;
      if (parts.length > 1) {
        var prefix = scope.lookup(parts.first).getter;
        if (prefix is! PrefixElement) return null;
        scope = prefix.scope;
      }
      var getter = scope.lookup(parts.last).getter;
      if (getter is PropertyAccessorElement) type = getter.returnType;
    } else {
      type = reader.peek('type')?.objectValue.toFunctionValue()?.returnType;
    }
    if (type is! InterfaceType) return null;
    var graphQLType = [
      type,
      ...type.allSupertypes,
    ].firstWhereOrNull((type) => type.element.name == 'GraphQLType');
    return graphQLType?.typeArguments.firstOrNull;
  }();

  /// Whether the values of the field's GraphQL type have the type of [value].
  bool _isGraphQLValue(DartObject value) {
    if (_explicit == null) return true;
    var type = _explicitValueType, given = value.type;
    return type != null &&
        type is! DynamicType &&
        given != null &&
        clazz.library.typeSystem.isSubtypeOf(given, type);
  }

  /// The default as a value of the field's GraphQL type, whose enums have
  /// strings as values; `null` if there is none, or if it is not known.
  late final String? _graphQLDefault = switch (_default) {
    var value? when _isGraphQLValue(value) => _literalOf(
      value,
      (_) => _explicit == null ? 'String' : null,
      (_, name) => _explicit == null ? "'${_noInterpolation(name)}'" : null,
    ),
    _ => null,
  };

  /// The code of [value], if it is made of literals and of the enum values that
  /// [enumValue] gives the code of, and [enumType] that of their type.
  String? _literalOf(
    DartObject value,
    String? Function(DartType type) enumType,
    String? Function(DartType type, String name) enumValue,
  ) {
    if (value.toStringValue() case var string?) {
      return '${literalString2(string).accept(DartEmitter())}';
    }
    if (value.toBoolValue() ?? value.toIntValue() case var literal?) {
      return '$literal';
    }
    if (value.toDoubleValue() case var number?) {
      return number.isFinite ? '$number' : null;
    }
    if (value.type?.element is EnumElement) {
      // Not that of `value.variable`, which can be a constant that holds it.
      var name = value.getField('_name')?.toStringValue();
      return name == null ? null : enumValue(value.type!, name);
    }
    if (value.toListValue() case var items?) {
      var literals = [
        for (var item in items) _literalOf(item, enumType, enumValue),
      ];
      if (literals.contains(null)) return null;
      // Typed, as nothing in the schema's code tells the type of its items.
      var type = _literalType(
        (value.type as InterfaceType).typeArguments.single,
        enumType,
      );
      return type == null ? null : 'const <$type>[${literals.join(', ')}]';
    }
    return null;
  }

  /// The code of [type], of the items of a list for [_literalOf].
  String? _literalType(
    DartType type,
    String? Function(DartType type) enumType,
  ) {
    if (type.element is EnumElement) return enumType(type);
    if (type.isDartCoreList) {
      var item = _literalType(
        (type as InterfaceType).typeArguments.single,
        enumType,
      );
      return item == null ? null : 'List<$item>';
    }
    return type.isDartCoreString ||
            type.isDartCoreInt ||
            type.isDartCoreDouble ||
            type.isDartCoreBool
        ? type.element!.displayName
        : null;
  }

  /// The field of the input type.
  Expression get field {
    var type = _explicit ?? _typeOf(_type);
    // A default that the schema cannot tell is used by the function, so that
    // the field can be omitted.
    if (!_isNullable && (_default == null || _graphQLDefault != null)) {
      type = type.property('nonNullable').call([]);
    }

    var named = <String, Expression>{};
    if (_graphQLDefault case var value?) {
      named['defaultValue'] = CodeExpression(Code(value));
    }
    var docComment = _sources
        .map((source) => source.documentationComment)
        .nonNulls
        .firstOrNull;
    _applyDescription(named, _annotated, docComment);
    return refer('inputField').call([literalString2(name), type], named);
  }

  /// The code of the constructor's argument, read from the map `input`.
  String get argument {
    var key = "'${_noInterpolation(name)}'";
    var value = _read(_type, 'input[$key]', 0);
    var defaultCode = _defaultCode;
    if (defaultCode == null) return value;
    // A given null is not replaced by the default, if it can be the value.
    return _isNullable
        ? 'input.containsKey($key) ? $value : $defaultCode'
        : 'input[$key] == null ? $defaultCode : $value';
  }

  /// The nullable GraphQL type of [type].
  Expression _typeOf(DartType type) {
    if (type.isDartCoreString) return refer('graphQLString');
    if (type.isDartCoreInt) return refer('graphQLInt');
    if (type.isDartCoreDouble) return refer('graphQLFloat');
    if (type.isDartCoreBool) return refer('graphQLBoolean');
    if (_isDateTime(type)) return refer('graphQLDate');
    if (_itemOf(type) case var item?) {
      var itemType = _typeOf(item);
      if (item.nullabilitySuffix != NullabilitySuffix.question) {
        itemType = itemType.property('nonNullable').call([]);
      }
      return refer('listOf').call([itemType]);
    }
    if (_isInputClass(type) || _isGeneratedEnum(type)) {
      return refer(_generatedName(type, 'GraphQLType'));
    }
    if (type.element case ClassElement element
        when _graphQLClassTypeChecker.hasAnnotationOf(element)) {
      _fail(
        'cannot be a "${element.displayName}", which is a @graphQLClass, for '
        'output. Use a @graphQLInputClass.',
      );
    }
    _fail(
      'has the type "$type", whose GraphQL type cannot be inferred. Annotate '
      'its class with @graphQLInputClass, or its enum with @graphQLClass, or '
      'set its type with @GraphQLDocumentation.',
    );
  }

  /// The code that converts [value], the code of a value that the GraphQL type
  /// gives, to [type]. It is within [depth] lists.
  String _read(DartType type, String value, int depth) {
    if (type is DynamicType) return value;
    var isNullable = type.nullabilitySuffix == NullabilitySuffix.question;
    String orNull(String code) =>
        isNullable ? '$value == null ? null : $code' : code;

    if (type.isDartCoreDouble) return orNull('($value as num).toDouble()');
    // An explicit type can be graphQLFloat, for more than the 32 bits of an Int.
    if (type.isDartCoreInt && _explicit != null) {
      return orNull('($value as num).toInt()');
    }
    if (_itemOf(type) case var item?) {
      var variable = 'item${depth == 0 ? '' : depth}';
      var items =
          'for (final $variable in $value as Iterable) '
          '${_read(item, variable, depth + 1)}';
      return orNull(type.isDartCoreSet ? '{$items}' : '[$items]');
    }
    if (_isInputClass(type)) {
      var create = _generatedName(type, 'FromInput');
      return orNull('$create($value as Map<String, dynamic>)');
    }
    if (type.element is EnumElement) {
      var name = _typeCode(type);
      var byName = '$name.values.byName($value as String)';
      // An explicit type can have the enum's values, or their names.
      return orNull(
        _explicit == null ? byName : '$value is $name ? $value : $byName',
      );
    }
    return '$value as ${_typeCode(type)}${isNullable ? '?' : ''}';
  }

  /// The type of the items, if [type] is a list, a set or an [Iterable].
  DartType? _itemOf(DartType type) =>
      type is InterfaceType &&
          (type.isDartCoreList || type.isDartCoreSet || type.isDartCoreIterable)
      ? type.typeArguments.single
      : null;

  bool _isDateTime(DartType type) =>
      type.element?.name == 'DateTime' &&
      (type.element?.library?.isDartCore ?? false);

  bool _isInputClass(DartType type) =>
      type.element is ClassElement &&
      _graphQLInputClass.hasAnnotationOf(type.element!);

  bool _isGeneratedEnum(DartType type) =>
      type.element is EnumElement &&
      _graphQLClassTypeChecker.hasAnnotationOf(type.element!);

  /// The name of what is generated for the class of [type], with [suffix].
  String _generatedName(DartType type, String suffix) {
    var parts = _typeCode(type).split('.');
    parts.last = '${ReCase(parts.last).camelCase}$suffix';
    return parts.join('.');
  }

  /// The code of [type] in the library of [clazz], without its `?`.
  String _typeCode(DartType type) {
    if (type is DynamicType) return 'dynamic';
    if (type is! InterfaceType) _fail('cannot have the type "$type".');
    var name = _nameIn(clazz.library, type.element);
    if (name == null) {
      _fail('has the type "$type", which its library must import.');
    }
    if (type.typeArguments.isEmpty) return name;
    String argument(DartType type) =>
        type.nullabilitySuffix == NullabilitySuffix.question
        ? '${_typeCode(type)}?'
        : _typeCode(type);
    return '$name<${type.typeArguments.map(argument).join(', ')}>';
  }
}

/// Finds the static members of [_owner] that code within it uses without its
/// name, which code elsewhere cannot.
class _StaticNames extends RecursiveAstVisitor<void> {
  _StaticNames(this._owner, this._onFound);

  final Element? _owner;
  final void Function(String name) _onFound;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    var element = node.element;
    if (element == null || element.enclosingElement != _owner) return;
    if (element is! PropertyAccessorElement &&
        element is! FieldElement &&
        element is! MethodElement) {
      return;
    }
    var isQualified = switch (node.parent) {
      PrefixedIdentifier(:var identifier) => identifier == node,
      PropertyAccess(:var propertyName) => propertyName == node,
      MethodInvocation(:var methodName, :var target) =>
        methodName == node && target != null,
      DotShorthandPropertyAccess() || DotShorthandInvocation() => true,
      _ => false,
    };
    if (!isQualified) _onFound(node.name);
  }
}
