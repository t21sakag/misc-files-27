import SwiftUI

extension Binding where Value == Bool {
    /// SwiftUI clears the value of an alert again once it has closed, while it updates the view. Writing an unchanged @Published value
    /// there publishes from within that update.
    var changesOnly: Binding<Bool> {
        Binding(get: { wrappedValue }, set: { if wrappedValue != $0 { wrappedValue = $0 } })
    }
}
