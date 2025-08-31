import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros
import SwiftDiagnostics
import Foundation

public struct ImmutableMacro: MemberAttributeMacro {

    public static func expansion(
        of node: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingAttributesFor member: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [AttributeSyntax] {

        guard declaration.is(StructDeclSyntax.self) else {
            let diagnostic = Diagnostic(
                node: node,
                message: ImmutableError.onlyForStructs
            )
            context.diagnose(diagnostic)
            return []
        }

        if let varDecl = member.as(VariableDeclSyntax.self) {
            if varDecl.bindingSpecifier.tokenKind == .keyword(.var) {

                let isStoredProperty = varDecl.bindings.allSatisfy { binding in
                    binding.accessorBlock == nil
                }

                if isStoredProperty {
                    let diagnostic = Diagnostic(
                        node: varDecl.bindingSpecifier,
                        message: ImmutableError.varNotAllowed(
                            propertyName: getPropertyName(from: varDecl)
                        )
                    )
                    context.diagnose(diagnostic)
                }
            }
        }

        return []
    }

    private static func getPropertyName(from varDecl: VariableDeclSyntax) -> String {
        return varDecl.bindings.first?.pattern.as(IdentifierPatternSyntax.self)?.identifier.text ?? "unknown"
    }
}

extension ImmutableMacro: MemberMacro {
    public static func expansion(
            of node: AttributeSyntax,
            providingMembersOf declaration: some DeclGroupSyntax,
            in context: some MacroExpansionContext
        ) throws -> [DeclSyntax] {
            guard let structDecl = declaration.as(StructDeclSyntax.self) else {
                return []
            }

            let properties = structDecl.memberBlock.members.compactMap { member -> VariableDeclSyntax? in
                member.decl.as(VariableDeclSyntax.self)
            }

            return [DeclSyntax(createCopyWithMethod(structName: structDecl.name, properties: properties))]
        }

        private static func createCopyWithMethod(
            structName: TokenSyntax,
            properties: [VariableDeclSyntax]
        ) -> FunctionDeclSyntax {
            let params = FunctionParameterClauseSyntax {
                for property in properties {
                    if let binding = property.bindings.first,
                       let name = binding.pattern.as(IdentifierPatternSyntax.self),
                       let type = binding.typeAnnotation?.type {
                        let isOptional = type.is(OptionalTypeSyntax.self)
                        FunctionParameterSyntax(
                            firstName: .identifier(name.identifier.text),
                            type: isOptional ? type : TypeSyntax(OptionalTypeSyntax(wrappedType: type)),
                            defaultValue: InitializerClauseSyntax(value: NilLiteralExprSyntax())
                        )
                    }
                }
            }

            let body = CodeBlockSyntax {
                ReturnStmtSyntax(
                    expression: FunctionCallExprSyntax(
                        calledExpression: DeclReferenceExprSyntax(baseName: structName),
                        leftParen: .leftParenToken(),
                        arguments: LabeledExprListSyntax {
                            for property in properties {
                                if let binding = property.bindings.first,
                                   let name = binding.pattern.as(IdentifierPatternSyntax.self) {
                                    LabeledExprSyntax(
                                        label: name.identifier,
                                        colon: .colonToken(),
                                        expression: ExprSyntax(
                                            InfixOperatorExprSyntax(
                                                leftOperand: DeclReferenceExprSyntax(baseName: .identifier(name.identifier.text)),
                                                operator: BinaryOperatorExprSyntax(operator: .binaryOperator("??")),
                                                rightOperand: MemberAccessExprSyntax(
                                                    base: DeclReferenceExprSyntax(baseName: .keyword(.self)),
                                                    declName: DeclReferenceExprSyntax(baseName: name.identifier)
                                                )
                                            )
                                        )
                                    )
                                }
                            }
                        },
                        rightParen: .rightParenToken()
                    )
                )
            }

            return FunctionDeclSyntax(
                modifiers: [DeclModifierSyntax(name: .keyword(.public))],
                funcKeyword: .keyword(.func),
                name: .identifier("copyWith"),
                signature: FunctionSignatureSyntax(
                    parameterClause: params,
                    returnClause: ReturnClauseSyntax(type: IdentifierTypeSyntax(name: structName))
                ),
                body: body
            )
        }
}

enum ImmutableError {
    case onlyForStructs
    case varNotAllowed(propertyName: String)
}

extension ImmutableError: DiagnosticMessage {
    var message: String {
        switch self {
        case .onlyForStructs:
            return "@Immutable can only be applied to structs."
        case .varNotAllowed(let propertyName):
            return "The '\(propertyName)' property cannot be defined as 'var'. In @Immutable structs, all stored properties must be 'let'."
        }
    }

    var diagnosticID: MessageID {
        switch self {
        case .onlyForStructs:
            return MessageID(domain: "ImmutableMacro", id: "onlyForStructs")
        case .varNotAllowed:
            return MessageID(domain: "ImmutableMacro", id: "varNotAllowed")
        }
    }

    var severity: DiagnosticSeverity {
        return .error
    }
}
