import Foundation
import Testing
@testable import VoiceInk

struct HistoryCSVExportTests {
    @Test func aQuotedPhraseComesBackAsWritten() {
        let text = #"He said "hello" today"#
        let rows = exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test func aTextThatStartsWithAQuoteComesBackAsWritten() {
        let text = #""Quoted from the start" and on"#
        let rows = exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test(arguments: ["A\rB", "A\r\nB", "A\nB", "one\r\n\r\ntwo"])
    func aLineBreakStaysInsideItsField(text: String) {
        let rows = exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test func aCommaNextToQuotesComesBackAsWritten() {
        let text = #"a,"b""#
        let rows = exportedRows([Transcription(text: text, duration: 1)])
        #expect(rows.map(\.count) == [10])
        #expect(rows.first?.first == text)
    }

    @Test func plainTextIsWrittenWithoutQuotes() {
        let csv = VoiceInkCSVExportService().generateCSV(for: [Transcription(text: "Plain text", duration: 1)])
        #expect(csv.contains("\nPlain text,,,,,,"))
    }

    @Test func everyTextColumnIsEscapedTheSameWay() {
        let record = Transcription(
            text: "transcript",
            duration: 2,
            enhancedText: #"say "hi""#,
            transcriptionModelName: "model\r\ntwo",
            aiEnhancementModelName: #"an "enhancer""#,
            promptName: "prompt\rname",
            modeName: #"mode "A", the first"#
        )
        let rows = exportedRows([record])
        #expect(rows.map(\.count) == [10])
        #expect(
            Array(rows.first?.prefix(6) ?? [])
                == [
                    "transcript", #"say "hi""#, #"an "enhancer""#, "prompt\rname", "model\r\ntwo",
                    #"mode "A", the first"#,
                ])
    }

    @Test func eachRecordIsOneRow() {
        let texts = ["first", #"a "second" one"#, "third\r\nwith a break", "fourth, with a comma", "fifth\rone"]
        let rows = exportedRows(texts.map { Transcription(text: $0, duration: 1) })
        #expect(rows.map(\.count) == [10, 10, 10, 10, 10])
        #expect(rows.map { $0[0] } == texts)
    }

    @Test func theHeaderNamesTenColumns() {
        let header = CSVReader.rows(of: VoiceInkCSVExportService().generateCSV(for: [])).first
        #expect(header?.count == 10)
        #expect(header?.first == "Original Transcript")
        #expect(header?.last == "Duration")
    }

    /// The rows of the export for these records, without the header.
    private func exportedRows(_ records: [Transcription]) -> [[String]] {
        Array(CSVReader.rows(of: VoiceInkCSVExportService().generateCSV(for: records)).dropFirst())
    }
}

/// Reads CSV the way spreadsheet programs and RFC 4180 do: a quote opens a quoted field only at the start of the
/// field, a doubled quote inside one is a single quote, and a line break ends the row unless it is inside quotes.
private enum CSVReader {
    static func rows(of text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var isQuoted = false
        var fieldHasStarted = false

        func endField() {
            row.append(String(field))
            field = String.UnicodeScalarView()
            fieldHasStarted = false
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
                }
            } else if scalar == "\"", !fieldHasStarted {
                isQuoted = true
                fieldHasStarted = true
            } else if scalar == "," {
                endField()
            } else if scalar == "\r" || scalar == "\n" {
                if scalar == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" { index += 1 }
                endRow()
            } else {
                field.append(scalar)
                fieldHasStarted = true
            }
            index += 1
        }
        if fieldHasStarted || !row.isEmpty { endRow() }
        return rows
    }
}
