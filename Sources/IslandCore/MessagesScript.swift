import Foundation

/// The AppleScript that sends one iMessage from this Mac to the user's own Apple Account.
/// The text is put into the script source, so it is escaped here, in one place that is
/// tested, and nowhere else.
public enum MessagesScript {
    /// An AppleScript expression for `text`: a string literal, or several joined with
    /// `linefeed`. A backslash, a quote or a line break in the text can never end the
    /// literal early.
    public static func quoted(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.map { literal(String($0)) }.joined(separator: " & linefeed & ")
    }

    private static func literal(_ line: String) -> String {
        var out = "\""
        for scalar in line.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\t": out += "\t"
            default:
                // Control characters have no place in a notification and no safe spelling.
                if scalar.value >= 0x20 && scalar.value != 0x7F { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }

    /// The iMessage account of the user's Apple Account is the enabled account whose
    /// description is `E:` and the address. `service type` is not usable on macOS 27, and
    /// `handle` is a reserved word in this dictionary.
    public static func sendSource(text: String) -> String {
        """
        tell application "Messages"
            set theAccount to missing value
            set theAddress to ""
            repeat with anAccount in accounts
                set theDescription to description of anAccount
                if theDescription is not missing value then
                    set descriptionText to theDescription as text
                    if descriptionText starts with "E:" and (enabled of anAccount) then
                        set theAccount to contents of anAccount
                        set theAddress to (characters 3 thru -1 of descriptionText) as text
                        exit repeat
                    end if
                end if
            end repeat
            if theAccount is missing value then error "no iMessage account" number \(noAccountError)
            send \(quoted(text)) to participant theAddress of theAccount
        end tell
        """
    }

    /// Raised by the script when no iMessage account is signed in.
    public static let noAccountError = 1001
    /// What macOS answers when the user has not allowed this app to control Messages.
    public static let notAuthorizedError = -1743
}
