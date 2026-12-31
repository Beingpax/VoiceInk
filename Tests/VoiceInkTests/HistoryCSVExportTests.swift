import Foundation
import Testing
@testable import VoiceInk

struct HistoryCSVExportTests {
    @Test func aQuotedPhraseComesBackAsWritten() throws {
        let text = #"He said "hello" today"#
        let rows = try exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test func aTextThatStartsWithAQuoteComesBackAsWritten() throws {
        let text = #""Quoted from the start" and on"#
        let rows = try exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test(arguments: ["A\rB", "A\r\nB", "A\nB", "one\r\n\r\ntwo"])
    func aLineBreakStaysInsideItsField(text: String) throws {
        let rows = try exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test(arguments: [
        "a\"\u{0301}b",
        "\"\u{0643}\u{062A}\u{0627}\u{0628}\"\u{200C}\u{0647}\u{0627}",
    ])
    func aQuoteFollowedByACombiningMarkComesBackAsWritten(text: String) throws {
        let rows = try exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test func aCommaNextToQuotesComesBackAsWritten() throws {
        let text = #"a,"b""#
        let rows = try exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test func plainTextIsWrittenWithoutQuotes() {
        let csv = VoiceInkCSVExportService().generateCSV(for: [Transcription(text: "Plain text", duration: 1)])
        #expect(csv.contains("\nPlain text,,,,,,"))
    }

    @Test func everyTextColumnIsEscapedTheSameWay() throws {
        let record = Transcription(
            text: "transcript",
            duration: 2,
            enhancedText: #"say "hi""#,
            transcriptionModelName: "model\r\ntwo",
            aiEnhancementModelName: #"an "enhancer""#,
            promptName: "prompt\rname",
            modeName: #"mode "A", the first"#
        )
        record.enhancementDuration = 1.5
        record.transcriptionDuration = 0.25
        record.timestamp = Date(timeIntervalSince1970: 1_767_225_600)
        let rows = try exportedRows([record])
        #expect(
            rows == [
                [
                    "transcript", #"say "hi""#, #"an "enhancer""#, "prompt\rname", "model\r\ntwo",
                    #"mode "A", the first"#, "1.5", "0.25", "2026-01-01T00:00:00Z", "2.0",
                ]
            ])
    }

    @Test func eachRecordIsOneRow() throws {
        let texts = ["first", #"a "second" one"#, "third\r\nwith a break", "fourth, with a comma", "fifth\rone"]
        let rows = try exportedRows(texts.map { Transcription(text: $0, duration: 1) })
        #expect(rows.map(\.count) == [10, 10, 10, 10, 10])
        #expect(rows.map { $0[0] } == texts)
    }

    @Test func theHeaderNamesTenColumns() throws {
        let header = try #require(CSVReader.rows(of: VoiceInkCSVExportService().generateCSV(for: []))).first
        #expect(
            header == [
                "Original Transcript", "Enhanced Transcript", "Enhancement Model", "Prompt Name", "Transcription Model",
                "Mode", "Enhancement Time", "Transcription Time", "Timestamp", "Duration",
            ])
    }

    /// The rows of the export for these records, without the header. Fails the test if the export is not valid CSV.
    private func exportedRows(_ records: [Transcription]) throws -> [[String]] {
        let rows = try #require(CSVReader.rows(of: VoiceInkCSVExportService().generateCSV(for: records)))
        return Array(rows.dropFirst())
    }
}

/// Reads CSV by the quoting rules of RFC 4180 and refuses text that breaks them: a quote may open a field only at
/// its start, a doubled quote inside a quoted field is one quote, and after the closing quote the field must end.
/// Outside quotes a CR, an LF or a CRLF ends the row, as in Excel and Python's csv module; RFC 4180 itself names
/// only CRLF. Returns nil for text that breaks the quoting rules.
private enum CSVReader {
    static func rows(of text: String) -> [[String]]? {
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var isQuoted = false
        var fieldHasStarted = false
        var quotedFieldHasEnded = false

        func endField() {
            row.append(String(field))
            field = String.UnicodeScalarView()
            fieldHasStarted = false
            quotedFieldHasEnded = false
        }
        func endRow() {
            endField()
            rows.append(row)
            row = []
        }

        let scalars = Array(text.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if isQuoted {
                if scalar != "\"" {
                    field.append(scalar)
                } else if index + 1 < scalars.count, scalars[index + 1] == "\"" {
                    field.append(scalar)
                    index += 1
                } else {
                    isQuoted = false
                    quotedFieldHasEnded = true
                }
            } else if scalar == "," {
                endField()
            } else if scalar == "\r" || scalar == "\n" {
                if scalar == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" { index += 1 }
                endRow()
            } else if quotedFieldHasEnded {
                return nil
            } else if scalar == "\"" {
                guard !fieldHasStarted else { return nil }
                isQuoted = true
                fieldHasStarted = true
            } else {
                field.append(scalar)
                fieldHasStarted = true
            }
            index += 1
        }
        guard !isQuoted else { return nil }
        if fieldHasStarted || !row.isEmpty { endRow() }
        return rows
    }
}
