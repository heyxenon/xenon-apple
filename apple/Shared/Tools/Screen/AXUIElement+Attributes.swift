#if os(macOS)
    import ApplicationServices

    extension AXUIElement {
        func value(_ attribute: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
            return value
        }

        func string(_ attribute: String) -> String? {
            value(attribute) as? String
        }

        func element(_ attribute: String) -> AXUIElement? {
            value(attribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        }

        private func axValue(_ attribute: String) -> AXValue? {
            value(attribute).flatMap { CFGetTypeID($0) == AXValueGetTypeID() ? ($0 as! AXValue) : nil }
        }

        var children: [AXUIElement] {
            value(kAXChildrenAttribute) as? [AXUIElement] ?? []
        }

        var frame: CGRect? {
            guard let position = axValue(kAXPositionAttribute), let size = axValue(kAXSizeAttribute) else { return nil }
            var origin = CGPoint.zero
            var extent = CGSize.zero
            AXValueGetValue(position, .cgPoint, &origin)
            AXValueGetValue(size, .cgSize, &extent)
            return CGRect(origin: origin, size: extent)
        }

        var actions: [String] {
            var names: CFArray?
            AXUIElementCopyActionNames(self, &names)
            return names as? [String] ?? []
        }

        // shownText is the first of the element's title, description, value and
        // placeholder that it has.
        var shownText: String {
            for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPlaceholderValueAttribute] {
                if let text = string(name), !text.isEmpty {
                    return text
                }
            }
            return ""
        }

        func canSet(_ attribute: String) -> Bool {
            var settable = DarwinBoolean(false)
            AXUIElementIsAttributeSettable(self, attribute as CFString, &settable)
            return settable.boolValue
        }
    }
#endif
