import Foundation

/// How far the scan in progress has come, for the scan screen.
struct ScanProgress: Equatable {
    var done: Int
    var total: Int
    /// True during the second pass, which downloads photos kept only in iCloud.
    var downloading = false

    /// Progress over the whole photo library, so the count only grows: photos read in an
    /// earlier scan count from the start, and a photo waiting for iCloud counts once it arrives.
    static func library(photos: Int, toRead: Int, finished: Int, downloading: Bool) -> ScanProgress {
        ScanProgress(done: min(photos - toRead + finished, photos), total: photos, downloading: downloading)
    }

    var fraction: Double { total > 0 ? min(Double(done) / Double(total), 1) : 0 }

    /// The count moves in small round steps instead of every photo: by 10 for photos on the
    /// iPhone, which are read quickly, and by 2 while photos download from iCloud, which is slow.
    var step: Int { downloading ? 2 : 10 }

    /// The count as the scan screen shows it: rounded down to a step, and exact once finished.
    var shown: ScanProgress {
        var copy = self
        copy.done = done >= total ? total : done / step * step
        return copy
    }
}
