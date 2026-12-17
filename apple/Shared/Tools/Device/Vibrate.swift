#if os(iOS)
    import AudioToolbox

    // vibrate buzzes the iPhone once, whatever the pattern, since iOS offers one
    // buzz and only to the app in front.
    struct Vibrate: Tool {
        let name = "vibrate"

        func run(_: [String: Any]) throws -> [String: Any] {
            guard inFront else {
                throw ToolError(word: "tools.buzz_open_only")
            }
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            return [:]
        }
    }
#endif
