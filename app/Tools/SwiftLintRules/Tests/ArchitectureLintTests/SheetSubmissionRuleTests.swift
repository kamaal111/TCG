import Testing

struct SheetSubmissionRuleTests {
    @Test(arguments: [
        ("TCGCards", "Button(action: save) { ProgressView() }", 1),
        ("TCGCards", "TCGSheetSubmitButton(title: title, isSubmitting: busy, canSubmit: true, action: save)", 0),
    ])
    func `Requires shared submit buttons`(target: String, source: String, count: Int) {
        #expect(architectureDiagnostics(target: target, source: source).count == count)
    }
}
