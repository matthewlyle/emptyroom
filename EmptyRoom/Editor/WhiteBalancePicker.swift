import Observation

/// Whether the white balance picker is waiting for a click on the photo. Shared by the White
/// Balance header's button and the photo.
@Observable
final class WhiteBalancePicker {
    var active = false
}
