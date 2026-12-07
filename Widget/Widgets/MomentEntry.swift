// One step of the widget's timeline: from `date` on, the lock screen shows `moment`.
// Holds no plan text of its own beyond what the Moment carries (a private block's Moment holds only "Busy").

import LabHubCore
import WidgetKit

struct MomentEntry: TimelineEntry {
    let date: Date
    let moment: Moment
}
