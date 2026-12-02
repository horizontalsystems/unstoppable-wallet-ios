import Testing
@testable import WalletCore

/// The XRP deposit identifier (Android `XrpDestinationTagTest`). Every case here is a way to lose
/// a deposit: a tag dropped, or a tag truncated into somebody else's order.
struct DestinationTagTests {
    @Test func wholeNumberWithinTheFieldIsATag() {
        #expect(DestinationTag.parse("0") == 0)
        #expect(DestinationTag.parse("123456") == 123_456)
        #expect(DestinationTag.parse("4294967295") == DestinationTag.max)
    }

    @Test func surroundingWhitespaceIsTrimmed() {
        #expect(DestinationTag.parse(" 123456 ") == 123_456)
        #expect(DestinationTag.parse("\n42\t") == 42)
    }

    @Test func anythingTheFieldCannotHoldIsNotATag() {
        #expect(DestinationTag.parse("4294967296") == nil)
        #expect(DestinationTag.parse("-1") == nil)
        #expect(DestinationTag.parse("1.5") == nil)
        #expect(DestinationTag.parse("1e3") == nil)
        #expect(DestinationTag.parse("1,234") == nil)
        #expect(DestinationTag.parse("0x10") == nil)
        #expect(DestinationTag.parse("abc") == nil)
    }

    @Test func emptyInputIsNotATag() {
        #expect(DestinationTag.parse("") == nil)
        #expect(DestinationTag.parse("   ") == nil)
    }

    /// Digits the ledger cannot hold either: the field is decimal, not any numeric script
    @Test func nonAsciiDigitsAreNotATag() {
        #expect(DestinationTag.parse("１２３") == nil)
        #expect(DestinationTag.parse("٤٢") == nil)
    }
}

/// Resolving the swap route's attachment into the tag (Android `DestinationTagTest`, the
/// resolution half). Each failure here is a deposit the provider could not match.
struct XrpSwapAttachmentTests {
    private func resolve(_ attachment: USwapMultiSwapApi.Attachment?) throws -> UInt32? {
        try USwapMultiSwapApi.Attachment.destinationTag(attachment)
    }

    @Test func numericDestinationTagResolves() throws {
        #expect(try resolve(.destinationTag("99")) == 99)
        #expect(try resolve(.destinationTag("0")) == 0)
        #expect(try resolve(.destinationTag("4294967295")) == DestinationTag.max)
    }

    @Test func noAttachmentMeansCreditedByAddressAlone() throws {
        #expect(try resolve(nil) == nil)
    }

    /// A text attachment would have to ride an XRPL memo, which providers do not read
    @Test func textAttachmentFailsTheRoute() {
        #expect(throws: USwapMultiSwapApi.Attachment.AttachmentError.unsupported) { try resolve(.text("order-42")) }
    }

    @Test func unknownAttachmentFailsTheRoute() {
        #expect(throws: USwapMultiSwapApi.Attachment.AttachmentError.unsupported) { try resolve(.unknown(type: "note", value: "x")) }
    }

    /// Truncating it would credit somebody else's order
    @Test func tagTheFieldCannotHoldFailsTheRoute() {
        #expect(throws: USwapMultiSwapApi.Attachment.AttachmentError.outOfRange) { try resolve(.destinationTag("4294967296")) }
        #expect(throws: USwapMultiSwapApi.Attachment.AttachmentError.outOfRange) { try resolve(.destinationTag("-1")) }
        #expect(throws: USwapMultiSwapApi.Attachment.AttachmentError.outOfRange) { try resolve(.destinationTag("abc")) }
    }
}
