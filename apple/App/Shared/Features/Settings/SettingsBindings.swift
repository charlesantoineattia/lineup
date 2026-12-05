import HubCore
import HubStore
import SwiftUI

extension SettingsStore {
    /// A control bound to one preference: shown at once, only that field saved behind.
    func preference<Value: Sendable>(_ keyPath: WritableKeyPath<Preferences, Value> & Sendable) -> Binding<Value> {
        Binding {
            self.preferences[keyPath: keyPath]
        } set: { value in
            self.updatePreferences { $0[keyPath: keyPath] = value }
        }
    }

    func device<Value>(_ keyPath: WritableKeyPath<DeviceSettings, Value>) -> Binding<Value> {
        Binding {
            self.device[keyPath: keyPath]
        } set: { value in
            self.updateDevice { $0[keyPath: keyPath] = value }
        }
    }

    func category(_ category: PushCategory) -> Binding<Bool> {
        Binding {
            self.preferences.isOn(category)
        } set: { isOn in
            self.updatePreferences { $0.notificationCategories[category] = isOn }
        }
    }
}
