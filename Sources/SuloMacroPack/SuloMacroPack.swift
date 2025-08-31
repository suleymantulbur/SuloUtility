@attached(member, names: arbitrary)
public macro Builder() = #externalMacro(module: "SuloMacroPackMacros", type: "BuilderMacro")

@attached(member, names: named(copyWith))
@attached(memberAttribute)
public macro Immutable() = #externalMacro(module: "SuloMacroPackMacros", type: "ImmutableMacro")
