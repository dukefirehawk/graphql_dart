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
    var names = <String>{};
    var map = _unusedName(element, 'input');
    for (var parameter in constructor.formalParameters) {
      var input = _InputParameter(element, parameter);
      var argument = input.isExcluded
          ? input.excludedArgument
          : input.argumentOf(map);
      if (!input.isExcluded) {
        if (!names.add(input.name)) {
          fail(
            'The constructor of "$name", a @graphQLInputClass, has several '
            'parameters for the field "${input.name}".',
          );
        }
        fields.add(input.field);
      }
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
              '/// Creates a [$name] from [$map], an argument of type '
                  '[${variable}GraphQLType].',
            ])
            ..returns = refer(name)
            ..requiredParameters.add(
              Parameter(
                (b) => b
                  ..name = map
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

/// [name], or one like it, that hides nothing which code in the library of
/// [clazz] can refer to, such as a constant or the prefix of an import.
String _unusedName(ClassElement clazz, String name) {
  var scope = clazz.library.firstFragment.scope;
  while (scope.lookup(name).getter != null) {
    name = '${name}_';
  }
  return name;
}

/// A parameter of the constructor of [clazz], as a field of its input type.
class _InputParameter {
  _InputParameter(this.clazz, this.parameter);

  final ClassElement clazz;
  final FormalParameterElement parameter;

  /// [parameter], and those it passes its value to: of a superclass, as
  /// `super.x`, and of the constructor that a factory redirects to.
  late final List<FormalParameterElement> _chain = () {
    var chain = [parameter];
    while (true) {
      var last = chain.last;
      var next = last is SuperFormalParameterElement
          ? last.superConstructorParameter
          : _redirected(last);
      if (next == null || chain.contains(next)) return chain;
      chain.add(next);
    }
  }();

  static FormalParameterElement? _redirected(FormalParameterElement parameter) {
    var constructor = parameter.enclosingElement;
    if (constructor is! ConstructorElement || !constructor.isFactory) {
      return null;
    }
    var others = constructor.redirectedConstructor?.formalParameters;
    if (others == null) return null;
    if (parameter.isNamed) {
      return others.firstWhereOrNull(
        (p) => p.isNamed && p.displayName == parameter.displayName,
      );
    }
    return others.elementAtOrNull(
      constructor.formalParameters.indexOf(parameter),
    );
  }

  /// Where annotations and doc comments are: the parameter, those of [_chain],
  /// and the field that it sets, with its getter.
  late final List<Element> _sources = () {
    var last = _chain.last;
    if (last is FieldFormalParameterElement) {
      return [..._chain, ?last.field, ?last.field?.getter];
    }

    // It is not known which field the constructor sets with it, so it is that
    // of the same name, which can be private.
    var classes = {
      for (var type in [
        clazz.thisType,
        if (last.enclosingElement?.enclosingElement case ClassElement owner)
          owner.thisType,
      ]) ...[type.element, ...type.allSupertypes.map((t) => t.element)],
    };
    var fields = [
      for (var type in classes)
        for (var field in type.fields)
          if (!field.isStatic) field,
    ];
    var sources = <Element>[
      ..._chain,
      for (var field in fields)
        if (_publicName(field) == name) ...[field, ?field.getter],
    ];
    if (sources.length == _chain.length && !_isExcludedBy(sources)) {
      for (var field in fields) {
        if (!_isExcludedBy([field, ?field.getter])) continue;
        _fail(
          'may set the excluded field "${field.displayName}", which cannot be '
          'told. Name the parameter as the field it sets, or annotate it with '
          '@exclude too.',
        );
      }
    }
    return sources;
  }();

  static bool _isExcludedBy(List<Element> sources) =>
      _hasExclusion(sources, unless: 'canDeserialize');

  static String _publicName(Element element) =>
      element.displayName.replaceFirst(RegExp('^_+'), '');

  DartType get _type => parameter.type;

  bool get _isNullable =>
      _type is DynamicType ||
      _type.nullabilitySuffix == NullabilitySuffix.question;

  /// The name in GraphQL, which has no use for the `_` of a private field.
  String get name => _publicName(parameter);

  /// The first of [_sources] whose `@GraphQLDocumentation` sets a type.
  late final Element? _typed = _sources.firstWhereOrNull((source) {
    var reader = ConstantReader(_graphQLDoc.firstAnnotationOf(source));
    return reader.peek('typeName') != null || reader.peek('type') != null;
  });

  late final Expression? _explicit = switch (_typed) {
    null => null,
    var source => _explicitType(clazz, parameter, source),
  };

  Never _fail(String message) => throw InvalidGenerationSourceError(
    'The parameter "${parameter.displayName}" of "${clazz.displayName}", a '
    '@graphQLInputClass, $message',
    element: parameter,
  );

  bool get isExcluded => _isExcludedBy(_sources);

  /// What an excluded parameter is given; `null` to leave it out.
  String? get excludedArgument {
    if (parameter.isRequired) {
      _fail('is excluded, so it must be optional.');
    }
    // One before others cannot be left out.
    return parameter.isNamed ? null : _defaultCode ?? 'null';
  }

  /// The parameter of [_chain] that declares the default.
  late final FormalParameterElement? _defaulted = parameter.isRequired
      ? null
      : _chain.firstWhereOrNull((p) => p.constantInitializer != null);

  /// The default of the parameter, if it is not `null`.
  late final DartObject? _default = () {
    var value = _defaulted?.computeConstantValue();
    if (value != null && !value.isNull) return value;
    if (parameter.isOptional && !_isNullable) {
      _fail('is optional, but its default value cannot be read.');
    }
    return null;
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

    var declared = _defaulted!;
    if (declared.library != clazz.library) {
      _fail(
        'needs a default value of its own, as that of another library cannot '
        'be read in this one.',
      );
    }
    // The function is not within the class, whose static members it must name.
    var owner = declared.enclosingElement?.enclosingElement;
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
    var reader = ConstantReader(_graphQLDoc.firstAnnotationOf(_typed!));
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
    if (!_fitsInt(value)) return false;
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

  /// Whether the integers in [value] have the 32 bits of an `Int`.
  static bool _fitsInt(DartObject value) {
    var number = value.toIntValue();
    if (number != null) return number == number.toSigned(32);
    return value.toListValue()?.every(_fitsInt) ?? true;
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
    for (var source in _sources) {
      _applyDescription(named, source, source.documentationComment);
      if (named.containsKey('description')) break;
    }
    return refer('inputField').call([literalString2(name), type], named);
  }

  /// The code of the constructor's argument, read from the map [input].
  String argumentOf(String input) {
    var key = "'${_noInterpolation(name)}'";
    var value = _read(_type, '$input[$key]', 0);
    var defaultCode = _defaultCode;
    if (defaultCode == null) return value;
    // A given null is not replaced by the default, if it can be the value.
    return _isNullable
        ? '$input.containsKey($key) ? $value : $defaultCode'
        : '$input[$key] == null ? $defaultCode : $value';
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
    if (type.isDartCoreInt &&
        _explicit != null &&
        !(_explicitValueType?.isDartCoreInt ?? false)) {
      var number = _unusedName(clazz, 'number');
      return orNull(
        'switch ($value) { '
        'final num $number when $number.isFinite && '
        '$number == $number.toInt() => $number.toInt(), '
        '_ => throw GraphQLException.fromMessage('
        "'Expected \"${_noInterpolation(name)}\" to be a whole number.') }",
      );
    }
    // Another explicit type can give the values of the class or enum itself.
    String unlessGiven(String code) {
      if (_explicit == null) return code;
      var name = _typeCode(type);
      // Only a variable is promoted by the test.
      var given = value.endsWith(']') ? '$value as $name' : value;
      return '$value is $name ? $given : $code';
    }

    if (_itemOf(type) case var item?) {
      var variable = _unusedName(clazz, 'item${depth == 0 ? '' : depth}');
      var items =
          'for (final $variable in $value as Iterable) '
          '${_read(item, variable, depth + 1)}';
      return orNull(type.isDartCoreSet ? '{$items}' : '[$items]');
    }
    if (_isInputClass(type)) {
      var create = _generatedName(type, 'FromInput');
      return orNull(unlessGiven('$create($value as Map<String, dynamic>)'));
    }
    if (type.element is EnumElement) {
      return orNull(
        unlessGiven('${_typeCode(type)}.values.byName($value as String)'),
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
