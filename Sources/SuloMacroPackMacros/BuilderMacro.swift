import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros
import SwiftDiagnostics

public struct BuilderMacro: MemberMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {

        guard let structDeclaration = declaration.as(StructDeclSyntax.self) else {
            throw BuilderMacroError.invalidDeclaration
        }

        let structName = structDeclaration.name.text
        let builderName = "\(structName)Builder"

        let properties = extractProperties(from: structDeclaration)

        var members: [DeclSyntax] = []

        let builderClass = try createBuilderClass(
            name: builderName,
            structName: structName,
            properties: properties,
            context: context
        )
        members.append(builderClass)

        let staticBuilderMethod = try createStaticBuilderMethod(
            builderName: builderName,
            context: context
        )
        members.append(DeclSyntax(staticBuilderMethod))

        return members
    }

    private static func extractProperties(from structDecl: StructDeclSyntax) -> [Property] {
        var properties: [Property] = []

        for member in structDecl.memberBlock.members {
            if let variableDecl = member.decl.as(VariableDeclSyntax.self) {
                for binding in variableDecl.bindings {
                    if let identifier = binding.pattern.as(IdentifierPatternSyntax.self),
                       let type = binding.typeAnnotation?.type {
                        let property = Property(
                            name: identifier.identifier.text,
                            type: type.description,
                            isOptional: type.is(OptionalTypeSyntax.self)
                        )
                        properties.append(property)
                    }
                }
            }
        }

        return properties
    }

    private static func createPrivateProperty(property: Property) -> VariableDeclSyntax {
        let baseType = IdentifierTypeSyntax(name: .identifier(property.type))

        let finalType: TypeSyntax = property.isOptional
            ? TypeSyntax(baseType)
            : TypeSyntax(OptionalTypeSyntax(
                wrappedType: baseType,
                questionMark: .postfixQuestionMarkToken()
            ))

        let typeAnnotation = TypeAnnotationSyntax(type: finalType)

        let identifierPattern = PatternBindingSyntax(
            pattern: IdentifierPatternSyntax(identifier: .identifier(property.underScored)),
            typeAnnotation: typeAnnotation
        )

        return VariableDeclSyntax(
            modifiers: [
                DeclModifierSyntax(name: .keyword(.private))
            ],
            bindingSpecifier: .keyword(.var),
            bindings: PatternBindingListSyntax([identifierPattern])
        )
    }


    private static func createDiscardableResultMethod(property: Property, returnType: String) -> FunctionDeclSyntax {
        let discardableAttribute = AttributeSyntax(
            attributeName: IdentifierTypeSyntax(name: .identifier("discardableResult"))
        )

        let assignment = ExprSyntax(
            SequenceExprSyntax(
                elements: ExprListSyntax([
                    ExprSyntax(
                        MemberAccessExprSyntax(
                            base: DeclReferenceExprSyntax(baseName: .keyword(.self)),
                            declName: DeclReferenceExprSyntax(baseName: .identifier(property.underScored))
                        )
                    ),
                    ExprSyntax(AssignmentExprSyntax()),
                    ExprSyntax(DeclReferenceExprSyntax(baseName: .identifier("value")))
                ])
            )
        )

        let returnSelf = ReturnStmtSyntax(
            expression: ExprSyntax(
                DeclReferenceExprSyntax(baseName: .keyword(.self))
            )
        )

        let syntax = FunctionDeclSyntax(
            attributes: [
                .attribute(discardableAttribute)
            ],
            modifiers: [
                DeclModifierSyntax(name: .keyword(.public))
            ],
            name: .identifier(property.name),
            signature: FunctionSignatureSyntax(
                parameterClause: FunctionParameterClauseSyntax(
                    parameters: [
                        FunctionParameterSyntax(
                            firstName: .wildcardToken(),
                            secondName: .identifier("value"),
                            type: IdentifierTypeSyntax(name: .identifier(property.type))
                        )
                    ]
                ),
                returnClause: ReturnClauseSyntax(
                    type: IdentifierTypeSyntax(name: .identifier(returnType))
                )
            ),
            body: CodeBlockSyntax(
                statements: CodeBlockItemListSyntax([
                    CodeBlockItemSyntax(item: .expr(assignment)),
                    CodeBlockItemSyntax(item: .stmt(StmtSyntax(returnSelf)))
                ])
            )
        )

        return syntax
    }

    private static func createGuardStatement(property: Property) -> GuardStmtSyntax {
        let pattern = PatternSyntax(IdentifierPatternSyntax(identifier: .identifier(property.name)))
        let initializer = InitializerClauseSyntax(
            equal: .equalToken(),
            value: MemberAccessExprSyntax(
                base: DeclReferenceExprSyntax(baseName: .keyword(.self)),
                declName: DeclReferenceExprSyntax(baseName: .identifier(property.underScored))
            )
        )

        let condition = ConditionElementSyntax(
            condition: .optionalBinding(
                OptionalBindingConditionSyntax(
                    bindingSpecifier: .keyword(.let),
                    pattern: pattern,
                    initializer: initializer
                )
            )
        )

        let fatalErrorCall = FunctionCallExprSyntax(
            calledExpression: DeclReferenceExprSyntax(baseName: .identifier("fatalError")),
            leftParen: .leftParenToken(),
            arguments: LabeledExprListSyntax([
                LabeledExprSyntax(
                    expression: StringLiteralExprSyntax(
                        openingQuote: .stringQuoteToken(),
                        segments: StringLiteralSegmentListSyntax([
                            .stringSegment(StringSegmentSyntax(content: .stringSegment("\(property.name) is required!")))
                        ]),
                        closingQuote: .stringQuoteToken()
                    )
                )
            ]),
            rightParen: .rightParenToken()
        )

        let body = CodeBlockSyntax(
            statements: CodeBlockItemListSyntax([
                CodeBlockItemSyntax(item: .stmt(StmtSyntax(ExpressionStmtSyntax(expression: fatalErrorCall))))
            ])
        )

        let guardStmt = GuardStmtSyntax(
            guardKeyword: .keyword(.guard),
            conditions: ConditionElementListSyntax([condition]),
            body: body
        )

        return guardStmt
    }

    private static func createBuilderClass(
        name: String,
        structName: String,
        properties: [Property],
        context: some MacroExpansionContext
    ) throws -> DeclSyntax {

        var variables = [VariableDeclSyntax]()
        var setterMethods = [FunctionDeclSyntax]()
        var buildMethodGuardStatements = [GuardStmtSyntax]()

        for property in properties {
            variables.append(createPrivateProperty(property: property))
            setterMethods.append(createDiscardableResultMethod(property: property, returnType: name))
            if !property.isOptional {
                buildMethodGuardStatements.append(createGuardStatement(property: property))
            }
        }

        let guardItems = buildMethodGuardStatements.map {
            CodeBlockItemSyntax(item: .stmt(StmtSyntax($0)))
        }

        let returnArguments = LabeledExprListSyntax(
            properties.enumerated().map { index, property in
                LabeledExprSyntax(
                    label: .identifier(property.name),
                    colon: .colonToken(trailingTrivia: .space),
                    expression: ExprSyntax(
                        DeclReferenceExprSyntax(baseName: .identifier(property.isOptional ? property.underScored : property.name))
                    ),
                    trailingComma: index == properties.count - 1
                        ? nil
                        : .commaToken(trailingTrivia: .space)
                )
            }
        )

        let returnStatement = ReturnStmtSyntax(
            leadingTrivia: .newlines(1),
            expression: ExprSyntax(
                FunctionCallExprSyntax(
                    calledExpression: ExprSyntax(
                        DeclReferenceExprSyntax(baseName: .identifier(structName))
                    ),
                    leftParen: .leftParenToken(),
                    arguments: returnArguments,
                    rightParen: .rightParenToken()
                )
            )
        )

        var bodyStatements = CodeBlockItemListSyntax(guardItems)
        bodyStatements.append(CodeBlockItemSyntax(item: .stmt(StmtSyntax(returnStatement))))

        let buildMethod = FunctionDeclSyntax(
            modifiers: [
                DeclModifierSyntax(name: .keyword(.public))
            ],
            name: .identifier("build"),
            signature: FunctionSignatureSyntax(
                parameterClause: FunctionParameterClauseSyntax(parameters: []),
                returnClause: ReturnClauseSyntax(
                    type: IdentifierTypeSyntax(name: .identifier(structName))
                )
            ),
            body: CodeBlockSyntax(
                statements: bodyStatements
            )
        )

        let privateInitializer = InitializerDeclSyntax(
            modifiers: [
                DeclModifierSyntax(name: .keyword(.fileprivate))
            ],
            optionalMark: nil,
            signature: FunctionSignatureSyntax(
                parameterClause: FunctionParameterClauseSyntax(parameters: [])
            ),
            body: CodeBlockSyntax(statements: CodeBlockItemListSyntax([]))
        )

        var classMembers: [MemberBlockItemSyntax] = []
        classMembers.append(contentsOf: variables.map { MemberBlockItemSyntax(decl: $0) })
        classMembers.append(MemberBlockItemSyntax(decl: privateInitializer))
        classMembers.append(contentsOf: setterMethods.map { MemberBlockItemSyntax(decl: $0) })
        classMembers.append(MemberBlockItemSyntax(decl: buildMethod))

        let classDecl = ClassDeclSyntax(
            modifiers: [DeclModifierSyntax(name: .keyword(.public))],
            name: .identifier(name),
            memberBlock: MemberBlockSyntax(
                members: MemberBlockItemListSyntax(classMembers)
            )
        )

        return DeclSyntax(classDecl)
    }

    private static func createStaticBuilderMethod(
        builderName: String,
        context: some MacroExpansionContext
    ) throws -> FunctionDeclSyntax {
        let syntax = FunctionDeclSyntax(
            modifiers: [
                DeclModifierSyntax(name: .keyword(.public)),
                DeclModifierSyntax(name: .keyword(.static))
            ],
            name: .init(stringLiteral: "builder"),
            signature: FunctionSignatureSyntax(
                parameterClause: FunctionParameterClauseSyntax(
                    parameters: FunctionParameterListSyntax([])
                ),
                returnClause: ReturnClauseSyntax(
                    type: IdentifierTypeSyntax(
                        name: .identifier(builderName)
                    )
                )
            ),
            body: CodeBlockSyntax(
                statements: CodeBlockItemListSyntax([
                    CodeBlockItemSyntax(
                        item: .stmt(StmtSyntax(
                            ReturnStmtSyntax(
                                expression: FunctionCallExprSyntax(
                                    calledExpression: DeclReferenceExprSyntax(baseName: .identifier(builderName)),
                                    leftParen: .leftParenToken(),
                                    arguments: LabeledExprListSyntax([]),
                                    rightParen: .rightParenToken()
                                )
                            )
                        ))
                    )
                ])
            )
        )
        return syntax
    }
}

private struct Property {
    let name: String
    let type: String
    let isOptional: Bool

    var underScored: String {return "_\(name)"}
}

public enum BuilderMacroError: Error, CustomStringConvertible {
    case invalidDeclaration
    case missingProperties

    public var description: String {
        switch self {
        case .invalidDeclaration:
            return "@Builder can only be applied to structs"
        case .missingProperties:
            return "Struct must have at least one property"
        }
    }
}
