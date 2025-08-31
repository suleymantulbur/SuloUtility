import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main
struct SuloMacroPackPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [
        BuilderMacro.self,
        ImmutableMacro.self
    ]
}
