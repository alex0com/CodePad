import Foundation

/// UTF-16 offsets of each line start, updated incrementally as the text changes.
nonisolated struct LineIndex: Sendable {
    private(set) var lineStarts: [Int] = [0]

    var lineCount: Int { lineStarts.count }

    init() {}

    init(text: NSString) {
        rebuild(text)
    }

    mutating func rebuild(_ text: NSString) {
        lineStarts = [0]
        lineStarts.append(contentsOf: Self.newlineOffsets(in: text, range: NSRange(location: 0, length: text.length)).map { $0 + 1 })
    }

    /// Updates the index after `editedRange` (new coordinates) replaced text, changing the length by `delta`.
    mutating func update(text: NSString, editedRange: NSRange, changeInLength delta: Int) {
        let oldEnd = editedRange.location + editedRange.length - delta
        // Starts in (location, oldEnd] came from newlines inside the replaced text.
        let removeFrom = upperBound(editedRange.location)
        let removeTo = upperBound(oldEnd)
        let inserted = Self.newlineOffsets(in: text, range: editedRange).map { $0 + 1 }
        var tail = Array(lineStarts[removeTo...])
        for i in tail.indices { tail[i] += delta }
        lineStarts.replaceSubrange(removeFrom..., with: inserted + tail)
    }

    /// Length in UTF-16 units of the longest line (excluding its newline).
    func longestLineLength(textLength: Int) -> Int {
        var longest = 0
        for i in lineStarts.indices {
            let end = i + 1 < lineStarts.count ? lineStarts[i + 1] - 1 : textLength
            longest = max(longest, end - lineStarts[i])
        }
        return longest
    }

    /// Zero-based line containing the UTF-16 offset.
    func line(containing offset: Int) -> Int {
        max(0, upperBound(offset) - 1)
    }

    func start(ofLine line: Int) -> Int {
        lineStarts[min(max(0, line), lineStarts.count - 1)]
    }

    func isLineStart(_ offset: Int) -> Bool {
        let line = line(containing: offset)
        return lineStarts[line] == offset
    }

    /// Index of the first line start strictly greater than `offset`.
    private func upperBound(_ offset: Int) -> Int {
        var low = 0, high = lineStarts.count
        while low < high {
            let mid = (low + high) / 2
            if lineStarts[mid] <= offset { low = mid + 1 } else { high = mid }
        }
        return low
    }

    static func newlineOffsets(in text: NSString, range: NSRange) -> [Int] {
        guard range.length > 0 else { return [] }
        var result: [Int] = []
        let chunk = 64 * 1024
        var buffer = [unichar](repeating: 0, count: chunk)
        var position = range.location
        let end = NSMaxRange(range)
        while position < end {
            let length = min(chunk, end - position)
            buffer.withUnsafeMutableBufferPointer { pointer in
                text.getCharacters(pointer.baseAddress!, range: NSRange(location: position, length: length))
                for i in 0..<length where pointer[i] == 10 {
                    result.append(position + i)
                }
            }
            position += length
        }
        return result
    }
}
