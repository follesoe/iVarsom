import AppIntents
import Foundation

// Keep title and description literals on @Property so Xcode can extract both.
// Before 27.3 each primitive has its own title-only initializer. Use those
// overloads to preserve the value types of existing shortcuts on older systems.
// The explicit policy selects the SDK initializer with its default behavior.
extension EntityProperty where Value.ValueType == Int {
    convenience init(title: LocalizedStringResource, description: LocalizedStringResource) {
        if #available(anyAppleOS 27.3, *) {
            self.init(title: title, description: description, authenticationPolicy: nil)
        } else {
            self.init(title: title)
        }
    }
}

extension EntityProperty where Value.ValueType == String {
    convenience init(title: LocalizedStringResource, description: LocalizedStringResource) {
        if #available(anyAppleOS 27.3, *) {
            self.init(title: title, description: description, authenticationPolicy: nil)
        } else {
            self.init(title: title)
        }
    }
}

extension EntityProperty where Value.ValueType == Date {
    convenience init(title: LocalizedStringResource, description: LocalizedStringResource) {
        if #available(anyAppleOS 27.3, *) {
            self.init(title: title, description: description, authenticationPolicy: nil)
        } else {
            self.init(title: title)
        }
    }
}

extension EntityProperty where Value.ValueType == Bool {
    convenience init(title: LocalizedStringResource, description: LocalizedStringResource) {
        if #available(anyAppleOS 27.3, *) {
            self.init(title: title, description: description, authenticationPolicy: nil)
        } else {
            self.init(title: title)
        }
    }
}

extension EntityProperty where Value.ValueType == URL {
    convenience init(title: LocalizedStringResource, description: LocalizedStringResource) {
        if #available(anyAppleOS 27.3, *) {
            self.init(title: title, description: description, authenticationPolicy: nil)
        } else {
            self.init(title: title)
        }
    }
}
