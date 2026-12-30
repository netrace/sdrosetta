#if PORTABLE
// Trying on the Mac what is meant for Windows: Foundation brings Apple's names along, these come first.
import Observing
package typealias ObservableObject = Observing.ObservableObject
package typealias Published = Observing.Published
package typealias AnyCancellable = Observing.AnyCancellable
#endif
