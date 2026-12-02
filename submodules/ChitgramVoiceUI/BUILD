load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

# Chitgram's voice changer list as a sheet rising from the bottom (Android VoiceChangerSheet). Kept apart from
# ChitgramVoice (pure Swift, used on the audio threads) and from ChitgramSettings, so the chat's input panel may show it.
swift_library(
    name = "ChitgramVoiceUI",
    module_name = "ChitgramVoiceUI",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    deps = [
        "//submodules/ChitgramCore",
        "//submodules/ChitgramVoice",
        "//submodules/AsyncDisplayKit:AsyncDisplayKit",
        "//submodules/Display:Display",
        "//submodules/TelegramPresentationData:TelegramPresentationData",
    ],
    visibility = [
        "//visibility:public",
    ],
)
