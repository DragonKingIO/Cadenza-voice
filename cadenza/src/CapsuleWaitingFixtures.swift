import AppKit

enum CapsuleWaitingFixtures {
    static func run(_ c: (String, Bool) -> Void) {
        guard !CharacterAssets.active else { return }
        let capsule = CapsuleWindowController(); capsule.suppressPresentation = true
        capsule.showRecord(elapsed: 0, shortcut: "⌥")
        c("Recording shows the meter without a recognition caption", !capsule.inspectRecognitionCaption())
        capsule.showRecognize()
        c("Recognition shows a readable label in place of the meter", capsule.inspectRecognitionCaption())
        capsule.showError("Error", action: .retry)
        c("An error clears the recognition label", !capsule.inspectRecognitionCaption())
        capsule.showRecognize()
        capsule.hide()
        c("Closing clears the recognition label", !capsule.inspectRecognitionCaption())
    }
}
