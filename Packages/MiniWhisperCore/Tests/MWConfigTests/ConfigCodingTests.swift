import Foundation
import MWOverlaySim
import Testing

@testable import MWConfig

@Suite struct ConfigCodingTests {
    /// The seven keys `config.py:DEFAULT_CONFIG` writes.
    private static let pythonDefaultsJSON = """
        {
          "hotkey": "shift+cmd_r",
          "submit_hotkey": "cmd_r",
          "cleanup_enabled": true,
          "sound_volume": 1.0,
          "streaming_enabled": true,
          "streaming_engine": "on_device",
          "pricing_overrides": {}
        }
        """

    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    private func saved(_ config: Config) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any])
    }

    @Test func decodesPythonDefaultsExactly() throws {
        let config = try decode(Self.pythonDefaultsJSON)

        #expect(config.hotkey == "shift+cmd_r")
        #expect(config.submitHotkey == "cmd_r")
        #expect(config.cleanupEnabled)
        #expect(config.soundVolume == 1.0)
        #expect(config.streamingEnabled)
        #expect(config.streamingEngine == .onDevice)
        #expect(config.pricingOverrides.isEmpty)
    }

    @Test func decodesNewKeysWithDefaults() throws {
        let config = try decode(Self.pythonDefaultsJSON)

        #expect(config.historyRetentionDays == 7)
        #expect(config.idleStopSeconds == 60)
        #expect(config.toggleMaxSeconds == 300)
        #expect(config.vocabulary == [])
        #expect(config.profiles == [])
        #expect(config.speechModelPrompted == false)
    }

    @Test func preservesUnknownKeysOnRoundTrip() throws {
        let json = """
            {"hotkey": "cmd+space", "future_flag": true, "future_count": 3,
             "future_nested": {"a": [1, "two", null], "b": 1.5}}
            """
        let config = try decode(json)

        let object = try #require(
            JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
        )
        #expect(object["future_flag"] as? Bool == true)
        #expect(object["future_count"] as? Int == 3)
        let nested = try #require(object["future_nested"] as? [String: Any])
        #expect(nested["a"] as? [Any] != nil)
        #expect(nested["b"] as? Double == 1.5)
        #expect(object["hotkey"] as? String == "cmd+space")
    }

    @Test func clampsBounds() throws {
        let high = try decode(
            #"{"history_retention_days": 99, "idle_stop_seconds": 9999, "toggle_max_seconds": 9999}"#
        ).validated()
        #expect(high.historyRetentionDays == 30)
        #expect(high.idleStopSeconds == 600)
        #expect(high.toggleMaxSeconds == 1800)

        let low = try decode(
            #"{"history_retention_days": -5, "idle_stop_seconds": 1, "toggle_max_seconds": 1}"#
        ).validated()
        #expect(low.historyRetentionDays == 0)
        #expect(low.idleStopSeconds == 10)
        #expect(low.toggleMaxSeconds == 60)
    }

    @Test func unknownSubmitKeyBecomesEnter() throws {
        let json = """
            {"profiles": [{"id": "1", "name": "Terminal", "bundle_ids": [],
              "cleanup_enabled": true, "submit_key": "double_enter", "cleanup_prompt": null}]}
            """
        #expect(try decode(json).profiles.first?.submitKey == .enter)
    }

    @Test func unrecognisedStreamingEngineIsIgnoredButPreserved() throws {
        // A value written by a newer build: not honoured here, but F2 forbids
        // destroying it on the next save.
        let config = try decode(#"{"streaming_engine": "future_engine"}"#)
        #expect(config.streamingEngine == nil)

        let saved = try JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
        #expect(saved?["streaming_engine"] as? String == "future_engine")
    }

    @Test func chosenStreamingEngineReplacesAnUnrecognisedOne() throws {
        var config = try decode(#"{"streaming_engine": "future_engine"}"#)
        config.streamingEngine = .openai

        let saved = try JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
        #expect(saved?["streaming_engine"] as? String == "openai")
    }

    @Test func meetingKeysAbsentTakeDefaults() throws {
        let config = try decode("{}")

        #expect(config.meetingHotkey == "ctrl+alt+cmd+m")
        #expect(config.meetingKeepAudio == true)
        #expect(config.meetingSystemAudioExplained == false)
        #expect(config.meetingEngine == nil)
        #expect(config.meetingUserName == nil)
    }

    @Test func meetingKeysRoundTrip() throws {
        let json = """
            {"meeting_hotkey": "ctrl+alt+m", "meeting_engine": "assemblyai_pro",
             "meeting_keep_audio": false, "meeting_user_name": "Ada",
             "meeting_system_audio_explained": true}
            """
        let config = try decode(json)
        #expect(config.meetingHotkey == "ctrl+alt+m")
        #expect(config.meetingEngine == .assemblyaiPro)
        #expect(config.meetingKeepAudio == false)
        #expect(config.meetingUserName == "Ada")
        #expect(config.meetingSystemAudioExplained == true)

        let saved = try #require(
            JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
        )
        #expect(saved["meeting_hotkey"] as? String == "ctrl+alt+m")
        #expect(saved["meeting_engine"] as? String == "assemblyai_pro")
        #expect(saved["meeting_keep_audio"] as? Bool == false)
        #expect(saved["meeting_user_name"] as? String == "Ada")
        #expect(saved["meeting_system_audio_explained"] as? Bool == true)
        #expect(try decode(String(decoding: config.encoded(), as: UTF8.self)) == config)
    }

    @Test func unrecognisedMeetingEngineIsIgnoredButPreserved() throws {
        let config = try decode(#"{"meeting_engine": "future_engine"}"#)
        #expect(config.meetingEngine == nil)

        let saved = try JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
        #expect(saved?["meeting_engine"] as? String == "future_engine")
    }

    @Test func meetingKeysNeverLandInExtra() throws {
        let config = try decode(
            #"{"meeting_hotkey": "ctrl+alt+m", "meeting_engine": "future_engine", "meeting_keep_audio": true,"#
                + #" "meeting_user_name": "Ada", "meeting_system_audio_explained": false}"#
        )

        #expect(config.extra.isEmpty)
    }

    @Test func optionalMeetingKeysAreOmittedWhenUnset() throws {
        let object = try #require(
            JSONSerialization.jsonObject(with: Config().encoded()) as? [String: Any]
        )

        #expect(!object.keys.contains("meeting_engine"))
        #expect(!object.keys.contains("meeting_user_name"))
        #expect(object["meeting_hotkey"] as? String == "ctrl+alt+cmd+m")
        #expect(CFGetTypeID(try #require(object["meeting_keep_audio"] as CFTypeRef?)) == CFBooleanGetTypeID())
        #expect(object["meeting_keep_audio"] as? Bool == true)
        #expect(object["meeting_system_audio_explained"] as? Bool == false)
    }

    @Test func namingKeysAbsentTakeDefaults() throws {
        let config = try decode("{}")

        #expect(config.meetingNamingEnabled == true)
        #expect(config.meetingNamingAutoApply == false)
        #expect(config.meetingUserNameAliases == [])
        #expect(config.meetingNamingExplained == false)
    }

    private static let namingJSON = """
        {"meeting_naming_enabled": false, "meeting_naming_auto_apply": true,
         "meeting_user_name_aliases": ["Chagri", "Jagri"], "meeting_naming_explained": true}
        """

    @Test func namingKeysRoundTrip() throws {
        let config = try decode(Self.namingJSON)
        #expect(config.meetingNamingEnabled == false)
        #expect(config.meetingNamingAutoApply == true)
        #expect(config.meetingUserNameAliases == ["Chagri", "Jagri"])
        #expect(config.meetingNamingExplained == true)

        let saved = try saved(config)
        #expect(saved["meeting_naming_enabled"] as? Bool == false)
        #expect(saved["meeting_naming_auto_apply"] as? Bool == true)
        #expect(saved["meeting_user_name_aliases"] as? [String] == ["Chagri", "Jagri"])
        #expect(saved["meeting_naming_explained"] as? Bool == true)
        #expect(try decode(String(decoding: config.encoded(), as: UTF8.self)) == config)
    }

    @Test func namingKeysNeverLandInExtra() throws {
        #expect(try decode(Self.namingJSON).extra.isEmpty)
    }

    @Test func namingKeysAreWrittenForANewConfig() throws {
        let object = try saved(Config())

        for key in ["meeting_naming_enabled", "meeting_naming_auto_apply", "meeting_naming_explained"] {
            #expect(CFGetTypeID(try #require(object[key] as CFTypeRef?)) == CFBooleanGetTypeID(), "\(key)")
        }
        #expect(object["meeting_naming_enabled"] as? Bool == true)
        #expect(object["meeting_naming_auto_apply"] as? Bool == false)
        #expect(object["meeting_naming_explained"] as? Bool == false)
        #expect(object["meeting_user_name_aliases"] as? [String] == [])
    }

    @Test func silenceStopAbsentTakesSixty() throws {
        #expect(try decode("{}").meetingSilenceStopSeconds == 60)
    }

    @Test(arguments: [0, 60, 120, 300])
    func silenceStopRoundTripsEachChoice(seconds: Int) throws {
        let config = try decode(#"{"meeting_silence_stop_seconds": \#(seconds)}"#)

        #expect(config.meetingSilenceStopSeconds == seconds)
        #expect(try saved(config)["meeting_silence_stop_seconds"] as? Int == seconds)
        #expect(Config.meetingSilenceStopChoices == [0, 60, 120, 300])
    }

    @Test func silenceStopOutsideTheChoicesValidatesToSixty() throws {
        for seconds in [45, -1, 61, 600] {
            var config = Config()
            config.meetingSilenceStopSeconds = seconds

            #expect(config.validated().meetingSilenceStopSeconds == 60, "\(seconds)")
        }

        #expect(try decode(#"{"meeting_silence_stop_seconds": "5"}"#).meetingSilenceStopSeconds == 60)
    }

    @Test func silenceStopIsWrittenForANewConfig() throws {
        #expect(try saved(Config())["meeting_silence_stop_seconds"] as? Int == 60)
    }

    @Test func silenceStopNeverLandsInExtra() throws {
        #expect(try decode(#"{"meeting_silence_stop_seconds": 120}"#).extra.isEmpty)
    }

    private static let voiceJSON = """
        {"voice_local_enabled": true, "voice_speechmatics_enabled": true,
         "voice_sure_threshold": 0.8, "voice_suggest_threshold": 0.6, "voice_margin": 0.15,
         "voice_min_speech_seconds": 25, "voice_buffer_seconds": 240,
         "voice_speechmatics_sensitivity": 0.95}
        """

    @Test func voiceKeysAbsentTakeTheDefaults() throws {
        #expect(try decode("{}").voice == VoiceSettings())
    }

    @Test func voiceKeysRoundTrip() throws {
        let config = try decode(Self.voiceJSON)
        #expect(config.voice.localEnabled == true)
        #expect(config.voice.speechmaticsEnabled == true)
        #expect(config.voice.sureThreshold == 0.8)
        #expect(config.voice.suggestionThreshold == 0.6)
        #expect(config.voice.margin == 0.15)
        #expect(config.voice.minimumSpeechSeconds == 25)
        #expect(config.voice.bufferSeconds == 240)
        #expect(config.voice.speechmaticsSensitivity == 0.95)

        let saved = try saved(config)
        #expect(saved["voice_local_enabled"] as? Bool == true)
        #expect(saved["voice_speechmatics_enabled"] as? Bool == true)
        #expect(saved["voice_sure_threshold"] as? Double == 0.8)
        #expect(saved["voice_suggest_threshold"] as? Double == 0.6)
        #expect(saved["voice_margin"] as? Double == 0.15)
        #expect(saved["voice_min_speech_seconds"] as? Double == 25)
        #expect(saved["voice_buffer_seconds"] as? Double == 240)
        #expect(saved["voice_speechmatics_sensitivity"] as? Double == 0.95)
        #expect(try decode(String(decoding: config.encoded(), as: UTF8.self)) == config)
    }

    /// A throw from `Config.init(from:)` makes `ConfigStore` back the whole file up as
    /// corrupt, so a bad tuning value must cost that value only.
    @Test func aWrongTypedVoiceKeyReadsAsItsDefault() throws {
        let config = try decode(
            #"{"hotkey": "cmd+space", "voice_sure_threshold": "high", "voice_local_enabled": 1}"#
        )

        #expect(config.voice == VoiceSettings())
        #expect(config.hotkey == "cmd+space")
        #expect(config.extra.isEmpty)
    }

    @Test func voiceKeysAreWrittenForANewConfig() throws {
        let object = try saved(Config())

        for key in ["voice_local_enabled", "voice_speechmatics_enabled"] {
            #expect(CFGetTypeID(try #require(object[key] as CFTypeRef?)) == CFBooleanGetTypeID(), "\(key)")
            #expect(object[key] as? Bool == false, "\(key)")
        }
        #expect(object["voice_sure_threshold"] as? Double == 0.70)
        #expect(object["voice_suggest_threshold"] as? Double == 0.50)
        #expect(object["voice_margin"] as? Double == 0.10)
        #expect(object["voice_min_speech_seconds"] as? Double == 15)
        #expect(object["voice_buffer_seconds"] as? Double == 120)
        #expect(object["voice_speechmatics_sensitivity"] as? Double == 0.80)
    }

    @Test func voiceKeysNeverLandInExtra() throws {
        #expect(try decode(Self.voiceJSON).extra.isEmpty)
    }

    @Test func validatedClampsTheVoiceValues() {
        var config = Config()
        config.voice.sureThreshold = 2

        #expect(config.validated().voice.sureThreshold == 0.95)
    }

    @Test func overlayStyleAbsentIsSoftMeter() throws {
        #expect(try decode("{}").overlayStyle == .softMeter)
    }

    @Test func everyOverlayStyleRawValueRoundTrips() throws {
        for style in OverlayStyle.allCases {
            let config = try decode(#"{"overlay_style": "\#(style.rawValue)"}"#)
            #expect(config.overlayStyle == style)

            let saved = try JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
            #expect(saved?["overlay_style"] as? String == style.rawValue)
        }
    }

    @Test func unrecognisedOverlayStyleIsIgnoredButPreserved() throws {
        let config = try decode(#"{"overlay_style": "nonsense"}"#)
        #expect(config.overlayStyle == .softMeter)

        let saved = try JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
        #expect(saved?["overlay_style"] as? String == "nonsense")
    }

    @Test func chosenOverlayStyleReplacesAnUnrecognisedOne() throws {
        var config = try decode(#"{"overlay_style": "nonsense"}"#)
        config.overlayStyle = .petalIris

        let saved = try JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
        #expect(saved?["overlay_style"] as? String == "petal_iris")
    }

    @Test func overlayStyleIsWrittenForANewConfig() throws {
        let text = String(decoding: try Config().encoded(), as: UTF8.self)

        #expect(text.contains(#""overlay_style" : "soft_meter""#))
    }

    @Test func themeDefaultsToSystemAndIsWritten() throws {
        let config = try decode("{}")
        #expect(config.theme == .system)

        #expect(try saved(config)["theme"] as? String == "system")
    }

    @Test func themeRoundTripsEachValue() throws {
        #expect(AppTheme.allCases.map(\.rawValue) == ["system", "light", "dark"])

        for theme in AppTheme.allCases {
            let config = try decode(#"{"theme": "\#(theme.rawValue)"}"#)
            #expect(config.theme == theme)
            #expect(try saved(config)["theme"] as? String == theme.rawValue)
        }
    }

    @Test func unknownThemeReadsAsSystemAndSurvivesASave() throws {
        let config = try decode(#"{"theme": "sepia"}"#)
        #expect(config.theme == .system)
        // Kept as the theme's own raw value, not as an unknown key.
        #expect(config.extra.isEmpty)

        #expect(try saved(config)["theme"] as? String == "sepia")
    }

    /// `.system` included: it is what an unrecognised value already reads as, and choosing
    /// it must still replace the raw value.
    @Test func settingThemeClearsTheUnrecognisedValue() throws {
        for theme in AppTheme.allCases {
            var config = try decode(#"{"theme": "sepia"}"#)
            config.theme = theme

            #expect(try saved(config)["theme"] as? String == theme.rawValue)
        }
    }

    @Test func windowFrameRoundTrips() throws {
        let config = try decode(
            #"{"main_window_frame": {"x": -1440, "y": 80.5, "width": 1080, "height": 720}}"#
        )
        #expect(config.mainWindowFrame == WindowFrame(x: -1440, y: 80.5, width: 1080, height: 720))

        let frame = try #require(try saved(config)["main_window_frame"] as? [String: Double])
        #expect(frame == ["x": -1440, "y": 80.5, "width": 1080, "height": 720])
        #expect(try decode(String(decoding: config.encoded(), as: UTF8.self)) == config)
    }

    @Test func windowFrameAbsentIsNil() throws {
        var config = try decode("{}")
        #expect(config.mainWindowFrame == nil)
        #expect(try !saved(config).keys.contains("main_window_frame"))

        config.mainWindowFrame = WindowFrame(x: 0, y: 0, width: 900, height: 600)
        #expect(try saved(config).keys.contains("main_window_frame"))

        config.mainWindowFrame = nil
        #expect(try !saved(config).keys.contains("main_window_frame"))
    }

    /// A throw from `Config.init(from:)` makes `ConfigStore` back the whole file up as
    /// corrupt, so a bad frame must cost the frame only.
    @Test(arguments: [
        #""1080x720""#,
        #"{"x": 0, "y": 0, "height": 720}"#,
        #"{"x": 1e999, "y": 0, "width": 1080, "height": 720}"#,
    ])
    func malformedWindowFrameReadsAsAbsentAndKeepsTheRestOfTheConfig(frame: String) throws {
        let config = try decode(#"{"hotkey": "cmd+space", "main_window_frame": \#(frame)}"#)

        #expect(config.mainWindowFrame == nil)
        #expect(config.hotkey == "cmd+space")
        #expect(config.extra.isEmpty)
    }

    /// `JSONDecoder` refuses `1e999` by default; one set to accept non-finite spellings
    /// hands them over, so the frame has to check its own numbers.
    @Test func nonFiniteWindowFrameReadsAsAbsentWhateverTheDecoderAllows() throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan"
        )
        func decoded(frame: [String: Any]) throws -> Config {
            let json: [String: Any] = ["hotkey": "cmd+space", "main_window_frame": frame]
            return try decoder.decode(Config.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let finite: [String: Any] = ["x": 0, "y": 0, "width": 1080, "height": 720]
        #expect(try decoded(frame: finite).mainWindowFrame != nil)

        for member in finite.keys.sorted() {
            for spelling in ["inf", "-inf", "nan"] {
                var frame = finite
                frame[member] = spelling
                let config = try decoded(frame: frame)

                #expect(config.mainWindowFrame == nil, "\(member): \(spelling)")
                #expect(config.hotkey == "cmd+space")
            }
        }
    }

    @Test func themeAndWindowFrameNeverLandInExtra() throws {
        let config = try decode(
            #"{"theme": "dark", "main_window_frame": {"x": 0, "y": 0, "width": 900, "height": 600}}"#
        )

        #expect(config.extra.isEmpty)
    }

    @Test func updateChannelAbsentIsReleaseAndIsWritten() throws {
        let config = try decode("{}")
        #expect(config.updateChannel == .release)

        #expect(try saved(config)["update_channel"] as? String == "release")
        let text = String(decoding: try Config().encoded(), as: UTF8.self)
        #expect(text.contains(#""update_channel" : "release""#))
    }

    @Test func updateChannelRoundTripsEachValue() throws {
        #expect(UpdateChannel.allCases.map(\.rawValue) == ["release", "beta"])

        for channel in UpdateChannel.allCases {
            let config = try decode(#"{"update_channel": "\#(channel.rawValue)"}"#)
            #expect(config.updateChannel == channel)
            #expect(try saved(config)["update_channel"] as? String == channel.rawValue)
        }
    }

    @Test func unknownUpdateChannelReadsAsReleaseAndSurvivesASave() throws {
        let config = try decode(#"{"update_channel": "nightly"}"#)
        #expect(config.updateChannel == .release)
        // Kept as the channel's own raw value, not as an unknown key.
        #expect(config.extra.isEmpty)

        #expect(try saved(config)["update_channel"] as? String == "nightly")
    }

    /// `.release` included: it is what an unrecognised value already reads as, and choosing
    /// it must still replace the raw value.
    @Test func settingUpdateChannelClearsTheUnrecognisedValue() throws {
        for channel in UpdateChannel.allCases {
            var config = try decode(#"{"update_channel": "nightly"}"#)
            config.updateChannel = channel

            #expect(try saved(config)["update_channel"] as? String == channel.rawValue)
        }
    }

    @Test func wrongTypedUpdateChannelThrows() {
        #expect(throws: (any Error).self) { try decode(#"{"update_channel": 1}"#) }
    }

    @Test func updateChannelNeverLandsInExtra() throws {
        #expect(try decode(#"{"update_channel": "beta"}"#).extra.isEmpty)
    }

    private static let timelineJSON = #"{"timeline_sidebar_folded": true, "typing_wpm": 65}"#

    /// An absent key means the default, which is written back.
    @Test func timelineKeysAbsentTakeDefaults() throws {
        let config = try decode("{}")
        #expect(config.timelineSidebarFolded == false)
        #expect(config.typingWPM == 40)

        let saved = try saved(config)
        #expect(saved["timeline_sidebar_folded"] as? Bool == false)
        #expect(saved["typing_wpm"] as? Int == 40)
    }

    @Test func timelineKeysRoundTrip() throws {
        let config = try decode(Self.timelineJSON)
        #expect(config.timelineSidebarFolded == true)
        #expect(config.typingWPM == 65)

        let saved = try saved(config)
        #expect(saved["timeline_sidebar_folded"] as? Bool == true)
        #expect(saved["typing_wpm"] as? Int == 65)
        #expect(try decode(String(decoding: config.encoded(), as: UTF8.self)) == config)
    }

    @Test func timelineKeysNeverLandInExtra() throws {
        #expect(try decode(Self.timelineJSON).extra.isEmpty)
    }

    @Test func timelineKeysAreWrittenForANewConfig() throws {
        let object = try saved(Config())

        let folded = try #require(object["timeline_sidebar_folded"] as CFTypeRef?)
        #expect(CFGetTypeID(folded) == CFBooleanGetTypeID())
        #expect(object["timeline_sidebar_folded"] as? Bool == false)
        #expect(object["typing_wpm"] as? Int == 40)
    }

    /// A throw from `Config.init(from:)` makes `ConfigStore` back the whole file up as
    /// corrupt, so a bad typing speed must cost that value only.
    @Test(arguments: [#""fast""#, "40.5", "true", "null"])
    func aWrongTypedTypingSpeedReadsAsForty(value: String) throws {
        let config = try decode(#"{"hotkey": "cmd+space", "typing_wpm": \#(value)}"#)

        #expect(config.typingWPM == 40)
        #expect(config.hotkey == "cmd+space")
        #expect(config.extra.isEmpty)
    }

    @Test(arguments: [#""yes""#, "1", "null"])
    func aWrongTypedFoldFlagReadsFalse(value: String) throws {
        let config = try decode(#"{"hotkey": "cmd+space", "timeline_sidebar_folded": \#(value)}"#)

        #expect(config.timelineSidebarFolded == false)
        #expect(config.hotkey == "cmd+space")
        #expect(config.extra.isEmpty)
    }

    @Test func validatedClampsTheTypingSpeed() {
        for (stored, expected) in [(5, 10), (200, 120), (10, 10), (120, 120), (55, 55)] {
            var config = Config()
            config.typingWPM = stored

            #expect(config.validated().typingWPM == expected, "\(stored)")
        }
    }

    private static let graphJSON = """
        {"graph_range": "90d", "graph_nodes": "people", "graph_view": "3d", "graph_cloud_words": 60}
        """

    /// An absent key means the default, which is written back.
    @Test func graphKeysAbsentTakeDefaults() throws {
        let config = try decode("{}")
        #expect(config.graphRange == "all")
        #expect(config.graphNodes == "both")
        #expect(config.graphView == "2d")
        #expect(config.graphCloudWords == 40)

        let saved = try saved(config)
        #expect(saved["graph_range"] as? String == "all")
        #expect(saved["graph_nodes"] as? String == "both")
        #expect(saved["graph_view"] as? String == "2d")
        #expect(saved["graph_cloud_words"] as? Int == 40)
    }

    @Test func graphKeysRoundTrip() throws {
        let config = try decode(Self.graphJSON)
        #expect(config.graphRange == "90d")
        #expect(config.graphNodes == "people")
        #expect(config.graphView == "3d")
        #expect(config.graphCloudWords == 60)

        let saved = try saved(config)
        #expect(saved["graph_range"] as? String == "90d")
        #expect(saved["graph_nodes"] as? String == "people")
        #expect(saved["graph_view"] as? String == "3d")
        #expect(saved["graph_cloud_words"] as? Int == 60)
        #expect(try decode(String(decoding: config.encoded(), as: UTF8.self)) == config)
        #expect(config.extra.isEmpty)
    }

    @Test func eachGraphChoiceRoundTrips() throws {
        #expect(Config.graphRangeChoices == ["all", "12m", "90d"])
        #expect(Config.graphNodesChoices == ["people", "topics", "both"])
        #expect(Config.graphViewChoices == ["2d", "3d"])
        for range in Config.graphRangeChoices {
            #expect(try decode(#"{"graph_range": "\#(range)"}"#).graphRange == range)
        }
        for nodes in Config.graphNodesChoices {
            #expect(try decode(#"{"graph_nodes": "\#(nodes)"}"#).graphNodes == nodes)
        }
        for view in Config.graphViewChoices {
            #expect(try decode(#"{"graph_view": "\#(view)"}"#).graphView == view)
        }
    }

    @Test(arguments: [#""forever""#, #""3D""#, #""""#])
    func anUnknownGraphStringReadsAsItsDefault(value: String) throws {
        let config = try decode(
            #"{"hotkey": "cmd+space", "graph_range": \#(value), "graph_nodes": \#(value), "graph_view": \#(value)}"#
        )

        #expect(config.graphRange == "all")
        #expect(config.graphNodes == "both")
        #expect(config.graphView == "2d")
        #expect(config.hotkey == "cmd+space")
        #expect(config.extra.isEmpty)
        let saved = try saved(config)
        #expect(saved["graph_range"] as? String == "all")
        #expect(saved["graph_nodes"] as? String == "both")
        #expect(saved["graph_view"] as? String == "2d")
    }

    /// A throw from `Config.init(from:)` makes `ConfigStore` back the whole file up as
    /// corrupt, so a wrong-typed graph key must cost that value only.
    @Test(arguments: ["1", "true", "null", #"["all"]"#])
    func aWrongTypedGraphStringReadsAsItsDefault(value: String) throws {
        let config = try decode(
            #"{"hotkey": "cmd+space", "graph_range": \#(value), "graph_nodes": \#(value), "graph_view": \#(value)}"#
        )

        #expect(config.graphRange == "all")
        #expect(config.graphNodes == "both")
        #expect(config.graphView == "2d")
        #expect(config.hotkey == "cmd+space")
        #expect(config.extra.isEmpty)
    }

    @Test(arguments: [#""forty""#, "40.5", "true", "null"])
    func aWrongTypedCloudSizeReadsAsForty(value: String) throws {
        let config = try decode(#"{"hotkey": "cmd+space", "graph_cloud_words": \#(value)}"#)

        #expect(config.graphCloudWords == 40)
        #expect(config.hotkey == "cmd+space")
        #expect(config.extra.isEmpty)
    }

    @Test func validatedRoundsAndClampsTheCloudSize() {
        let cases = [(44, 40), (45, 50), (5, 20), (130, 100), (20, 20), (100, 100), (15, 20), (96, 100), (70, 70), (.max, 100), (.min, 20)]
        for (stored, expected) in cases {
            var config = Config()
            config.graphCloudWords = stored

            #expect(config.validated().graphCloudWords == expected, "\(stored)")
        }
    }

    @Test func validatedResetsAnUnknownGraphString() {
        var config = Config()
        config.graphRange = "forever"
        config.graphNodes = "neither"
        config.graphView = "4d"

        let validated = config.validated()
        #expect(validated.graphRange == "all")
        #expect(validated.graphNodes == "both")
        #expect(validated.graphView == "2d")
    }

    @Test func graphKeysAreWrittenForANewConfig() throws {
        let object = try saved(Config())
        #expect(object["graph_range"] as? String == "all")
        #expect(object["graph_nodes"] as? String == "both")
        #expect(object["graph_view"] as? String == "2d")
        #expect(object["graph_cloud_words"] as? Int == 40)
    }

    /// A config written before the graph keys existed decodes as it did, with every
    /// unknown key still in `extra`.
    @Test func aConfigFromBeforeTheGraphKeysDecodesUnchanged() throws {
        let config = try decode(
            #"{"hotkey": "cmd+space", "typing_wpm": 65, "future_flag": true}"#
        )

        #expect(config.hotkey == "cmd+space")
        #expect(config.typingWPM == 65)
        #expect(config.extra == ["future_flag": .bool(true)])
        #expect(config.graphRange == "all")
        #expect(config.graphNodes == "both")
        #expect(config.graphView == "2d")
        #expect(config.graphCloudWords == 40)
    }

    @Test func duplicateBundleIDKeepsFirstProfile() throws {
        let json = """
            {"profiles": [
              {"id": "1", "name": "Terminal", "bundle_ids": ["com.apple.Terminal", "com.apple.Terminal"],
               "cleanup_enabled": false, "submit_key": "enter", "cleanup_prompt": null},
              {"id": "2", "name": "Slack", "bundle_ids": ["com.apple.Terminal", "com.tinyspeck.slackmacgap"],
               "cleanup_enabled": true, "submit_key": "cmd_enter", "cleanup_prompt": null}]}
            """
        let config = try decode(json).validated()

        #expect(config.profiles.count == 2)
        #expect(config.profiles.first?.bundleIDs == ["com.apple.Terminal"])
        #expect(config.profiles.last?.bundleIDs == ["com.tinyspeck.slackmacgap"])
    }

    @Test func streamingEngineAbsentIsNil() throws {
        #expect(try decode("{}").streamingEngine == nil)
    }

    @Test func speechAnalyzerIsAValidEngine() throws {
        #expect(try decode(#"{"streaming_engine": "speech_analyzer"}"#).streamingEngine == .speechAnalyzer)
        #expect(
            EngineName.allCases.map(\.rawValue)
                == ["speech_analyzer", "on_device", "openai", "elevenlabs", "speechmatics", "assemblyai"]
        )
    }

    @Test func assemblyAIIsAValidEngine() throws {
        #expect(try decode(#"{"streaming_engine": "assemblyai"}"#).streamingEngine == .assemblyai)
    }

    @Test func writesTwoSpaceIndentWithTrailingNewline() throws {
        let text = String(decoding: try Config().encoded(), as: UTF8.self)

        #expect(text.hasSuffix("}\n"))
        #expect(text.hasPrefix("{\n  \""))
        #expect(!text.contains("\n    \"hotkey"))
    }

    @Test func usageDictionaryRoundTrips() throws {
        let json = """
            {"usage": {"2026-09-01": {"input_tokens": 20, "output_tokens": 30,
              "streamed_seconds": {"on_device": 60.0}, "cost_usd": 0.05}}}
            """
        let config = try decode(json)
        #expect(
            config.usage["2026-09-01"]
                == DayUsage(
                    inputTokens: 20, outputTokens: 30,
                    streamedSeconds: ["on_device": 60.0], costUSD: 0.05
                )
        )

        let reloaded = try decode(String(decoding: config.encoded(), as: UTF8.self))
        #expect(reloaded.usage == config.usage)
    }

    /// N6: the Python app must still be able to read what this app writes.
    @Test func pythonReadableKeysAndTypes() throws {
        let object = try #require(
            JSONSerialization.jsonObject(with: Config().encoded()) as? [String: Any]
        )

        #expect(object["hotkey"] as? String == "shift+cmd_r")
        #expect(object["submit_hotkey"] as? String == "cmd_r")
        // Written only once chosen; absent leaves F32's default in charge.
        #expect(!object.keys.contains("streaming_engine"))
        #expect(CFGetTypeID(try #require(object["cleanup_enabled"] as CFTypeRef?)) == CFBooleanGetTypeID())
        #expect(CFGetTypeID(try #require(object["streaming_enabled"] as CFTypeRef?)) == CFBooleanGetTypeID())
        #expect(object["sound_volume"] as? Double == 1.0)
        #expect(object["pricing_overrides"] as? [String: Double] == [:])
    }

    @Test func decodesCorrectionsAndTally() throws {
        let json = """
            {"corrections": [
               {"id": "b2e7", "heard": "eefa", "write": "Aoife", "sounds_like": ["eefa", "eva"],
                "bundle_id": "com.tinyspeck.slackmacgap", "enabled": true},
               {"id": "9c10", "heard": "get hub", "write": "GitHub", "sounds_like": ["get hub"],
                "bundle_id": null, "enabled": false}],
             "correction_tally": [
               {"heard": "eefa", "count": 4, "last": "2026-09-05T16:07:00Z"}]}
            """
        let config = try decode(json)

        #expect(
            config.corrections == [
                CorrectionRule(
                    id: "b2e7", heard: "eefa", write: "Aoife", soundsLike: ["eefa", "eva"],
                    bundleID: "com.tinyspeck.slackmacgap", enabled: true
                ),
                CorrectionRule(
                    id: "9c10", heard: "get hub", write: "GitHub", soundsLike: ["get hub"],
                    bundleID: nil, enabled: false
                ),
            ]
        )
        #expect(
            config.correctionTally == [
                CorrectionTallyEntry(
                    heard: "eefa", count: 4,
                    last: ISO8601DateFormatter.mwConfig.date(from: "2026-09-05T16:07:00Z")!
                )
            ]
        )
    }

    @Test func correctionDefaultsOnDecode() throws {
        let config = try decode(#"{"corrections": [{"heard": "eefa", "write": "Aoife"}]}"#)

        let rule = try #require(config.corrections.first)
        #expect(UUID(uuidString: rule.id) != nil)
        #expect(rule.soundsLike == [])
        #expect(rule.enabled)
        #expect(rule.bundleID == nil)
    }

    @Test func correctionsRoundTripWithExplicitNullBundleID() throws {
        var config = Config()
        config.corrections = [CorrectionRule(id: "9c10", heard: "get hub", write: "GitHub")]
        config.correctionTally = [
            CorrectionTallyEntry(
                heard: "get hub", count: 2,
                last: try #require(ISO8601DateFormatter.mwConfig.date(from: "2026-09-04T09:12:41Z"))
            )
        ]

        let object = try #require(
            JSONSerialization.jsonObject(with: config.encoded()) as? [String: Any]
        )
        let rule = try #require((object["corrections"] as? [[String: Any]])?.first)
        #expect(rule["bundle_id"] is NSNull)
        #expect(rule["heard"] as? String == "get hub")
        #expect(rule["sounds_like"] as? [String] == [])
        #expect(CFGetTypeID(try #require(rule["enabled"] as CFTypeRef?)) == CFBooleanGetTypeID())
        let entry = try #require((object["correction_tally"] as? [[String: Any]])?.first)
        #expect(entry["last"] as? String == "2026-09-04T09:12:41Z")
        #expect(entry["count"] as? Int == 2)

        let reloaded = try decode(String(decoding: config.encoded(), as: UTF8.self))
        #expect(reloaded.corrections == config.corrections)
        #expect(reloaded.correctionTally == config.correctionTally)
    }

    @Test func correctionKeysNeverLandInExtra() throws {
        let config = try decode(
            #"{"corrections": [{"heard": "a", "write": "b"}], "correction_tally": []}"#
        )

        #expect(config.extra["corrections"] == nil)
        #expect(config.extra["correction_tally"] == nil)
    }

    @Test func malformedTallyTimestampDecodesAsDistantPast() throws {
        let config = try decode(
            #"{"correction_tally": [{"heard": "eefa", "count": 1, "last": "yesterday"}]}"#
        )

        #expect(config.correctionTally.first?.last == .distantPast)
    }

    @Test func validatedNormalisesAndDropsInvalidRules() throws {
        let json = """
            {"corrections": [
               {"id": "1", "heard": "  get   hub ", "write": " Git  Hub ",
                "sounds_like": ["  get  hub ", "   ", ""], "bundle_id": null, "enabled": true},
               {"id": "2", "heard": "get hub", "write": "GitHub", "bundle_id": null, "enabled": true},
               {"id": "3", "heard": "get hub", "write": "GitHub",
                "bundle_id": "com.tinyspeck.slackmacgap", "enabled": true},
               {"id": "4", "heard": "   ", "write": "GitHub", "bundle_id": null, "enabled": true},
               {"id": "5", "heard": "eefa", "write": "  ", "bundle_id": null, "enabled": true}]}
            """
        let config = try decode(json).validated()

        #expect(config.corrections.map(\.id) == ["1", "3"])
        let first = try #require(config.corrections.first)
        #expect(first.heard == "get hub")
        #expect(first.write == "Git Hub")
        #expect(first.soundsLike == ["get hub"])
    }

    @Test func phraseKeyNormalisesAndLowercases() {
        #expect(PhraseKey.normalised("  Get   Hub\n") == "Get Hub")
        #expect(PhraseKey.normalised("e\u{0301}efa") == "\u{00E9}efa")
        #expect(PhraseKey.key("  Get   Hub ") == "get hub")
        #expect(PhraseKey.key("") == "")
    }
}
