import AppKit
import Darwin
import ServiceManagement

private struct NetworkSnapshot {
    let receivedBytes: UInt64
    let sentBytes: UInt64
    let timestamp: TimeInterval
    let interfaceCount: Int
}

private struct NetworkRate {
    let receivedBytesPerSecond: Double
    let sentBytesPerSecond: Double
    let interfaceCount: Int
}

private struct AppSettings: Equatable {
    var refreshInterval: TimeInterval
    var showsStatusIcon: Bool
    var launchesAtLogin: Bool
    var showsNetworkInStatusBar: Bool
    var showsCPUInStatusBar: Bool
    var showsMemoryInStatusBar: Bool

    static let defaultRefreshInterval: TimeInterval = 1.0
    static let refreshIntervals: [(label: String, value: TimeInterval)] = [
        ("0.5 秒", 0.5),
        ("1 秒", 1.0),
        ("2 秒", 2.0),
        ("5 秒", 5.0)
    ]

    static func load() -> AppSettings {
        let defaults = UserDefaults.standard
        let savedInterval = defaults.double(forKey: Keys.refreshInterval)
        let refreshInterval = refreshIntervals.contains { $0.value == savedInterval }
            ? savedInterval
            : defaultRefreshInterval

        let showsStatusIcon: Bool
        if defaults.object(forKey: Keys.showsStatusIcon) == nil {
            showsStatusIcon = true
        } else {
            showsStatusIcon = defaults.bool(forKey: Keys.showsStatusIcon)
        }

        var settings = AppSettings(
            refreshInterval: refreshInterval,
            showsStatusIcon: showsStatusIcon,
            launchesAtLogin: LoginItemManager.isEnabledOrPending,
            showsNetworkInStatusBar: boolValue(for: Keys.showsNetworkInStatusBar, defaultValue: true),
            showsCPUInStatusBar: boolValue(for: Keys.showsCPUInStatusBar, defaultValue: true),
            showsMemoryInStatusBar: boolValue(for: Keys.showsMemoryInStatusBar, defaultValue: true)
        )

        if !settings.showsNetworkInStatusBar,
           !settings.showsCPUInStatusBar,
           !settings.showsMemoryInStatusBar {
            settings.showsNetworkInStatusBar = true
        }

        return settings
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(refreshInterval, forKey: Keys.refreshInterval)
        defaults.set(showsStatusIcon, forKey: Keys.showsStatusIcon)
        defaults.set(showsNetworkInStatusBar, forKey: Keys.showsNetworkInStatusBar)
        defaults.set(showsCPUInStatusBar, forKey: Keys.showsCPUInStatusBar)
        defaults.set(showsMemoryInStatusBar, forKey: Keys.showsMemoryInStatusBar)
    }

    static private func boolValue(for key: String, defaultValue: Bool) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key) != nil else {
            return defaultValue
        }

        return defaults.bool(forKey: key)
    }

    private enum Keys {
        static let refreshInterval = "refreshInterval"
        static let showsStatusIcon = "showsStatusIcon"
        static let showsNetworkInStatusBar = "showsNetworkInStatusBar"
        static let showsCPUInStatusBar = "showsCPUInStatusBar"
        static let showsMemoryInStatusBar = "showsMemoryInStatusBar"
    }
}

private enum LoginItemManager {
    static var isEnabledOrPending: Bool {
        let status = SMAppService.mainApp.status
        return status == .enabled || status == .requiresApproval
    }

    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    static var statusText: String {
        switch SMAppService.mainApp.status {
        case .enabled:
            return "已开启"
        case .requiresApproval:
            return "需要在系统设置中允许"
        case .notRegistered:
            return "未开启"
        case .notFound:
            return "请从 Network Monitor.app 运行"
        @unknown default:
            return "状态未知"
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp

        if enabled {
            guard service.status != .enabled, service.status != .requiresApproval else {
                return
            }

            try service.register()
        } else {
            guard service.status != .notRegistered else {
                return
            }

            try service.unregister()
        }
    }
}

private final class NetworkStatsReader {
    func read() -> NetworkSnapshot {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var countedInterfaces = 0

        guard getifaddrs(&interfaces) == 0, let firstInterface = interfaces else {
            return NetworkSnapshot(
                receivedBytes: 0,
                sentBytes: 0,
                timestamp: Date().timeIntervalSince1970,
                interfaceCount: 0
            )
        }

        defer { freeifaddrs(interfaces) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstInterface
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }

            let address = current.pointee.ifa_addr
            guard address?.pointee.sa_family == UInt8(AF_LINK) else {
                continue
            }

            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_RUNNING) != 0,
                  (flags & IFF_LOOPBACK) == 0 else {
                continue
            }

            guard let dataPointer = current.pointee.ifa_data else {
                continue
            }

            let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
            received += UInt64(data.ifi_ibytes)
            sent += UInt64(data.ifi_obytes)
            countedInterfaces += 1
        }

        return NetworkSnapshot(
            receivedBytes: received,
            sentBytes: sent,
            timestamp: Date().timeIntervalSince1970,
            interfaceCount: countedInterfaces
        )
    }
}

private final class RateCalculator {
    private var previousSnapshot: NetworkSnapshot?

    func update(with snapshot: NetworkSnapshot) -> NetworkRate {
        defer { previousSnapshot = snapshot }

        guard let previousSnapshot else {
            return NetworkRate(
                receivedBytesPerSecond: 0,
                sentBytesPerSecond: 0,
                interfaceCount: snapshot.interfaceCount
            )
        }

        let elapsed = max(snapshot.timestamp - previousSnapshot.timestamp, 0.001)
        let receivedDelta = monotonicDelta(current: snapshot.receivedBytes, previous: previousSnapshot.receivedBytes)
        let sentDelta = monotonicDelta(current: snapshot.sentBytes, previous: previousSnapshot.sentBytes)

        return NetworkRate(
            receivedBytesPerSecond: Double(receivedDelta) / elapsed,
            sentBytesPerSecond: Double(sentDelta) / elapsed,
            interfaceCount: snapshot.interfaceCount
        )
    }

    private func monotonicDelta(current: UInt64, previous: UInt64) -> UInt64 {
        current >= previous ? current - previous : 0
    }
}

private final class ByteRateFormatter {
    private let units = ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"]
    private let statusValueCharacterWidth = 10

    func string(from bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0 else {
            return "0 B/s"
        }

        var value = bytesPerSecond
        var unitIndex = 0

        while value >= 1024, unitIndex < units.count - 1 {
            value /= 1024
            unitIndex += 1
        }

        let precision: Int
        if value >= 100 || unitIndex == 0 {
            precision = 0
        } else if value >= 10 {
            precision = 1
        } else {
            precision = 2
        }

        return String(format: "%.\(precision)f %@", value, units[unitIndex])
    }

    func fixedWidthStatusString(from formattedRate: String) -> String {
        let paddingCount = max(0, statusValueCharacterWidth - formattedRate.count)
        return String(repeating: " ", count: paddingCount) + formattedRate
    }
}

private struct MemoryUsage {
    let usedBytes: UInt64
    let totalBytes: UInt64
    let percentUsed: Double
}

private final class CPUUsageReader {
    private struct Ticks {
        let user: UInt64
        let system: UInt64
        let idle: UInt64
        let nice: UInt64
    }

    private var previousTicks: Ticks?

    func readPercent() -> Double {
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0
        var cpuCount: natural_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &cpuInfo,
            &cpuInfoCount
        )

        guard result == KERN_SUCCESS, let cpuInfo else {
            return 0
        }

        defer {
            let byteCount = vm_size_t(Int(cpuInfoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: cpuInfo)), byteCount)
        }

        let values = UnsafeBufferPointer(start: cpuInfo, count: Int(cpuInfoCount))
        let stateCount = Int(CPU_STATE_MAX)
        var current = Ticks(user: 0, system: 0, idle: 0, nice: 0)

        for cpuIndex in 0..<Int(cpuCount) {
            let offset = cpuIndex * stateCount
            guard offset + stateCount <= values.count else {
                continue
            }

            current = Ticks(
                user: current.user + UInt64(max(0, values[offset + Int(CPU_STATE_USER)])),
                system: current.system + UInt64(max(0, values[offset + Int(CPU_STATE_SYSTEM)])),
                idle: current.idle + UInt64(max(0, values[offset + Int(CPU_STATE_IDLE)])),
                nice: current.nice + UInt64(max(0, values[offset + Int(CPU_STATE_NICE)]))
            )
        }

        defer { previousTicks = current }

        guard let previousTicks else {
            return 0
        }

        let userDelta = current.user >= previousTicks.user ? current.user - previousTicks.user : 0
        let systemDelta = current.system >= previousTicks.system ? current.system - previousTicks.system : 0
        let idleDelta = current.idle >= previousTicks.idle ? current.idle - previousTicks.idle : 0
        let niceDelta = current.nice >= previousTicks.nice ? current.nice - previousTicks.nice : 0
        let activeDelta = userDelta + systemDelta + niceDelta
        let totalDelta = activeDelta + idleDelta

        guard totalDelta > 0 else {
            return 0
        }

        return min(100, max(0, Double(activeDelta) / Double(totalDelta) * 100))
    }
}

private final class MemoryUsageReader {
    func read() -> MemoryUsage {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, reboundPointer, &count)
            }
        }

        guard result == KERN_SUCCESS, pageSize > 0 else {
            return MemoryUsage(usedBytes: 0, totalBytes: totalBytes, percentUsed: 0)
        }

        let freePages = UInt64(stats.free_count) + UInt64(stats.speculative_count)
        let freeBytes = freePages * UInt64(pageSize)
        let usedBytes = totalBytes > freeBytes ? totalBytes - freeBytes : 0
        let percentUsed = totalBytes > 0 ? Double(usedBytes) / Double(totalBytes) * 100 : 0

        return MemoryUsage(
            usedBytes: usedBytes,
            totalBytes: totalBytes,
            percentUsed: min(100, max(0, percentUsed))
        )
    }
}

private final class SystemMetricFormatter {
    private let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter
    }()

    func cpuStatusString(percent: Double) -> String {
        String(format: "CPU %3.0f%%", percent)
    }

    func memoryStatusString(percent: Double) -> String {
        String(format: "MEM %3.0f%%", percent)
    }

    func cpuMenuString(percent: Double) -> String {
        String(format: "CPU: %.1f%%", percent)
    }

    func memoryMenuString(_ usage: MemoryUsage) -> String {
        let used = byteFormatter.string(fromByteCount: Int64(usage.usedBytes))
        let total = byteFormatter.string(fromByteCount: Int64(usage.totalBytes))
        return String(format: "内存: %@ / %@ (%.0f%%)", used, total, usage.percentUsed)
    }
}

private enum LogoImageFactory {
    static func bundledAppIcon() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") else {
            return nil
        }

        return NSImage(contentsOf: url)
    }

    static func appLogo(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()

        let rect = NSRect(x: 0, y: 0, width: size, height: size)
        let cornerRadius = size * 0.22
        let background = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

        NSGradient(
            starting: NSColor(calibratedRed: 0.03, green: 0.42, blue: 0.46, alpha: 1.0),
            ending: NSColor(calibratedRed: 0.08, green: 0.20, blue: 0.58, alpha: 1.0)
        )?.draw(in: background, angle: 35)

        drawWave(
            in: rect.insetBy(dx: size * 0.18, dy: size * 0.30),
            color: NSColor.white.withAlphaComponent(0.95),
            lineWidth: size * 0.065
        )

        drawArrow(
            from: CGPoint(x: size * 0.28, y: size * 0.66),
            to: CGPoint(x: size * 0.74, y: size * 0.66),
            color: NSColor(calibratedRed: 0.73, green: 0.95, blue: 1.0, alpha: 1.0),
            lineWidth: size * 0.055
        )

        drawArrow(
            from: CGPoint(x: size * 0.72, y: size * 0.34),
            to: CGPoint(x: size * 0.26, y: size * 0.34),
            color: NSColor(calibratedRed: 0.96, green: 1.0, blue: 0.75, alpha: 1.0),
            lineWidth: size * 0.055
        )

        image.unlockFocus()
        return image
    }

    static func statusIcon() -> NSImage {
        let size: CGFloat = 16
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()

        let rect = NSRect(x: 1.5, y: 1.5, width: 13, height: 13)
        let circle = NSBezierPath(ovalIn: rect)
        NSColor.black.setStroke()
        circle.lineWidth = 1.4
        circle.stroke()

        drawArrow(
            from: CGPoint(x: 4.0, y: 9.4),
            to: CGPoint(x: 11.4, y: 9.4),
            color: .black,
            lineWidth: 1.4
        )
        drawArrow(
            from: CGPoint(x: 12.0, y: 6.2),
            to: CGPoint(x: 4.6, y: 6.2),
            color: .black,
            lineWidth: 1.4
        )

        image.unlockFocus()
        image.isTemplate = true
        return image
    }

    private static func drawWave(in rect: NSRect, color: NSColor, lineWidth: CGFloat) {
        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = lineWidth

        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.curve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            controlPoint1: CGPoint(x: rect.minX + rect.width * 0.24, y: rect.maxY),
            controlPoint2: CGPoint(x: rect.minX + rect.width * 0.76, y: rect.minY)
        )

        color.setStroke()
        path.stroke()
    }

    private static func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor, lineWidth: CGFloat) {
        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = lineWidth
        path.move(to: start)
        path.line(to: end)

        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLength = max(lineWidth * 3.4, 4)
        let wingAngle = CGFloat.pi * 0.78
        let pointA = CGPoint(
            x: end.x + cos(angle + wingAngle) * headLength,
            y: end.y + sin(angle + wingAngle) * headLength
        )
        let pointB = CGPoint(
            x: end.x + cos(angle - wingAngle) * headLength,
            y: end.y + sin(angle - wingAngle) * headLength
        )

        path.move(to: pointA)
        path.line(to: end)
        path.line(to: pointB)

        color.setStroke()
        path.stroke()
    }
}

private final class StatusBarMeterView: NSView {
    static private let font = NSFont.monospacedSystemFont(ofSize: 8.8, weight: .medium)

    var statusLines = ["↑      0 B/s", "↓      0 B/s"]
    var showsIcon = true

    override var isFlipped: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    static func preferredWidth(lines: [String], showsIcon: Bool) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let textWidth = lines
            .map { ($0 as NSString).size(withAttributes: attributes).width }
            .max() ?? 0
        let iconWidth: CGFloat = showsIcon ? 18 : 0
        return ceil(max(48, textWidth + iconWidth + 12))
    }

    func update(lines: [String], showsIcon: Bool) {
        self.statusLines = Array(lines.prefix(2))
        self.showsIcon = showsIcon
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let iconWidth: CGFloat = showsIcon ? 18 : 0
        let horizontalPadding: CGFloat = 6
        let lines = statusLines.isEmpty ? ["Network"] : Array(statusLines.prefix(2))
        let lineHeight: CGFloat = 9.2
        let gap: CGFloat = 0.8
        let totalTextHeight = lineHeight * CGFloat(lines.count) + gap * CGFloat(max(0, lines.count - 1))
        let startY = floor((bounds.height - totalTextHeight) / 2)
        let textRect = NSRect(
            x: iconWidth + horizontalPadding,
            y: startY,
            width: bounds.width - iconWidth - horizontalPadding * 2,
            height: totalTextHeight
        )

        if showsIcon {
            drawStatusIcon(
                in: NSRect(x: 4, y: floor((bounds.height - 13) / 2), width: 13, height: 13),
                color: .labelColor
            )
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byClipping

        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]

        for (index, line) in lines.enumerated() {
            drawLine(
                line,
                in: NSRect(
                    x: textRect.minX,
                    y: textRect.minY + CGFloat(index) * (lineHeight + gap),
                    width: textRect.width,
                    height: lineHeight
                ),
                attributes: attributes
            )
        }
    }

    private func drawLine(_ text: String, in rect: NSRect, attributes: [NSAttributedString.Key: Any]) {
        (text as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes
        )
    }

    private func drawStatusIcon(in rect: NSRect, color: NSColor) {
        color.setStroke()

        let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.7, dy: 0.7))
        circle.lineWidth = 1.25
        circle.stroke()

        drawArrow(
            from: CGPoint(x: rect.minX + 3.4, y: rect.minY + 4.6),
            to: CGPoint(x: rect.maxX - 3.0, y: rect.minY + 4.6),
            lineWidth: 1.2
        )
        drawArrow(
            from: CGPoint(x: rect.maxX - 3.4, y: rect.maxY - 4.5),
            to: CGPoint(x: rect.minX + 3.0, y: rect.maxY - 4.5),
            lineWidth: 1.2
        )
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, lineWidth: CGFloat) {
        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = lineWidth
        path.move(to: start)
        path.line(to: end)

        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLength: CGFloat = 2.7
        let wingAngle = CGFloat.pi * 0.78
        let pointA = CGPoint(
            x: end.x + cos(angle + wingAngle) * headLength,
            y: end.y + sin(angle + wingAngle) * headLength
        )
        let pointB = CGPoint(
            x: end.x + cos(angle - wingAngle) * headLength,
            y: end.y + sin(angle - wingAngle) * headLength
        )

        path.move(to: pointA)
        path.line(to: end)
        path.line(to: pointB)
        path.stroke()
    }
}

@MainActor
private final class SettingsWindowController: NSWindowController {
    var onSettingsChanged: ((AppSettings) -> Void)?

    private var settings: AppSettings
    private let refreshPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let statusIconCheckbox = NSButton(checkboxWithTitle: "状态栏显示 logo", target: nil, action: nil)
    private let networkMetricCheckbox = NSButton(checkboxWithTitle: "网络速率", target: nil, action: nil)
    private let cpuMetricCheckbox = NSButton(checkboxWithTitle: "CPU 使用率", target: nil, action: nil)
    private let memoryMetricCheckbox = NSButton(checkboxWithTitle: "内存使用率", target: nil, action: nil)
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "登录时自动启动", target: nil, action: nil)
    private let launchAtLoginStatusLabel = NSTextField(labelWithString: LoginItemManager.statusText)

    init(settings: AppSettings) {
        self.settings = settings

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 430),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        super.init(window: window)
        configureWindow()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func showWindow(_ sender: Any?) {
        settings.launchesAtLogin = LoginItemManager.isEnabledOrPending
        refreshLaunchAtLoginUI()
        super.showWindow(sender)
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureWindow() {
        guard let window else {
            return
        }

        window.title = "Network Monitor 设置"
        window.isReleasedWhenClosed = false
        window.contentView = makeContentView()
    }

    private func makeContentView() -> NSView {
        let contentView = NSView()

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 18
        root.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 18, right: 24)
        root.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            root.topAnchor.constraint(equalTo: contentView.topAnchor),
            root.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        root.addArrangedSubview(makeHeader())
        root.addArrangedSubview(makeSeparator())
        root.addArrangedSubview(makeSettingsForm())

        let note = NSTextField(labelWithString: "设置会自动保存，并立即应用到菜单栏显示。")
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabelColor
        root.addArrangedSubview(note)

        return contentView
    }

    private func makeHeader() -> NSView {
        let iconView = NSImageView()
        iconView.image = LogoImageFactory.bundledAppIcon() ?? LogoImageFactory.appLogo(size: 64)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 56),
            iconView.heightAnchor.constraint(equalToConstant: 56)
        ])

        let title = NSTextField(labelWithString: "Network Monitor")
        title.font = .systemFont(ofSize: 20, weight: .semibold)

        let subtitle = NSTextField(labelWithString: "菜单栏上行/下行速率监控")
        subtitle.font = .systemFont(ofSize: 13)
        subtitle.textColor = .secondaryLabelColor

        let textStack = NSStackView(views: [title, subtitle])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 4

        let header = NSStackView(views: [iconView, textStack])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 14
        return header
    }

    private func makeSeparator() -> NSView {
        let separator = NSBox()
        separator.boxType = .separator
        return separator
    }

    private func makeSettingsForm() -> NSView {
        refreshPopup.removeAllItems()
        for option in AppSettings.refreshIntervals {
            refreshPopup.addItem(withTitle: option.label)
            refreshPopup.lastItem?.representedObject = option.value
        }

        if let index = AppSettings.refreshIntervals.firstIndex(where: { $0.value == settings.refreshInterval }) {
            refreshPopup.selectItem(at: index)
        }

        refreshPopup.target = self
        refreshPopup.action = #selector(refreshIntervalChanged(_:))

        statusIconCheckbox.state = settings.showsStatusIcon ? .on : .off
        statusIconCheckbox.target = self
        statusIconCheckbox.action = #selector(statusIconChanged(_:))

        launchAtLoginCheckbox.state = LoginItemManager.isEnabledOrPending ? .on : .off
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(launchAtLoginChanged(_:))

        launchAtLoginStatusLabel.font = .systemFont(ofSize: 12)
        launchAtLoginStatusLabel.textColor = LoginItemManager.needsApproval ? .systemOrange : .secondaryLabelColor

        let launchAtLoginStack = NSStackView(views: [launchAtLoginCheckbox, launchAtLoginStatusLabel])
        launchAtLoginStack.orientation = .vertical
        launchAtLoginStack.alignment = .leading
        launchAtLoginStack.spacing = 3

        let form = NSStackView()
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 12
        form.addArrangedSubview(makeRow(label: "刷新间隔", control: refreshPopup))
        form.addArrangedSubview(makeRow(label: "显示", control: statusIconCheckbox))
        form.addArrangedSubview(makeRow(label: "状态栏", control: makeMetricCheckboxes()))
        form.addArrangedSubview(makeRow(label: "启动", control: launchAtLoginStack))
        form.addArrangedSubview(makeRow(label: "风扇", control: makeFanControlPlaceholder()))
        return form
    }

    private func makeMetricCheckboxes() -> NSView {
        networkMetricCheckbox.state = settings.showsNetworkInStatusBar ? .on : .off
        cpuMetricCheckbox.state = settings.showsCPUInStatusBar ? .on : .off
        memoryMetricCheckbox.state = settings.showsMemoryInStatusBar ? .on : .off

        for checkbox in [networkMetricCheckbox, cpuMetricCheckbox, memoryMetricCheckbox] {
            checkbox.target = self
            checkbox.action = #selector(statusMetricChanged(_:))
        }

        let stack = NSStackView(views: [networkMetricCheckbox, cpuMetricCheckbox, memoryMetricCheckbox])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        return stack
    }

    private func makeFanControlPlaceholder() -> NSView {
        let mode = NSPopUpButton(frame: .zero, pullsDown: false)
        mode.addItem(withTitle: "系统自动")
        mode.isEnabled = false

        let note = NSTextField(labelWithString: "风扇转速调节需要 SMC/特权 helper；当前版本暂不启用。")
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabelColor
        note.maximumNumberOfLines = 2
        note.lineBreakMode = .byWordWrapping

        let stack = NSStackView(views: [mode, note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        return stack
    }

    private func makeRow(label: String, control: NSView) -> NSView {
        let labelView = NSTextField(labelWithString: label)
        labelView.font = .systemFont(ofSize: 13, weight: .medium)
        labelView.alignment = .right
        labelView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            labelView.widthAnchor.constraint(equalToConstant: 72)
        ])

        let row = NSStackView(views: [labelView, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    @objc private func refreshIntervalChanged(_ sender: NSPopUpButton) {
        guard let value = sender.selectedItem?.representedObject as? TimeInterval else {
            return
        }

        settings.refreshInterval = value
        commitSettings()
    }

    @objc private func statusIconChanged(_ sender: NSButton) {
        settings.showsStatusIcon = sender.state == .on
        commitSettings()
    }

    @objc private func statusMetricChanged(_ sender: NSButton) {
        settings.showsNetworkInStatusBar = networkMetricCheckbox.state == .on
        settings.showsCPUInStatusBar = cpuMetricCheckbox.state == .on
        settings.showsMemoryInStatusBar = memoryMetricCheckbox.state == .on

        if !settings.showsNetworkInStatusBar,
           !settings.showsCPUInStatusBar,
           !settings.showsMemoryInStatusBar {
            sender.state = .on
            if sender === networkMetricCheckbox {
                settings.showsNetworkInStatusBar = true
            } else if sender === cpuMetricCheckbox {
                settings.showsCPUInStatusBar = true
            } else {
                settings.showsMemoryInStatusBar = true
            }

            showLaunchAtLoginAlert(
                message: "至少保留一个状态栏指标",
                detail: "状态栏需要显示网络、CPU 或内存中的至少一项。"
            )
        }

        commitSettings()
    }

    @objc private func launchAtLoginChanged(_ sender: NSButton) {
        let requestedState = sender.state == .on

        do {
            try LoginItemManager.setEnabled(requestedState)
            settings.launchesAtLogin = LoginItemManager.isEnabledOrPending
            refreshLaunchAtLoginUI()

            if requestedState, LoginItemManager.needsApproval {
                showLaunchAtLoginAlert(
                    message: "开机自启动需要批准",
                    detail: "macOS 已记录该请求，但需要你在“系统设置 -> 通用 -> 登录项”中允许 Network Monitor。"
                )
            }

            commitSettings()
        } catch {
            sender.state = settings.launchesAtLogin ? .on : .off
            refreshLaunchAtLoginUI()
            showLaunchAtLoginAlert(
                message: "无法更新开机自启动",
                detail: error.localizedDescription
            )
        }
    }

    private func refreshLaunchAtLoginUI() {
        launchAtLoginCheckbox.state = LoginItemManager.isEnabledOrPending ? .on : .off
        launchAtLoginStatusLabel.stringValue = LoginItemManager.statusText
        launchAtLoginStatusLabel.textColor = LoginItemManager.needsApproval ? .systemOrange : .secondaryLabelColor
    }

    private func showLaunchAtLoginAlert(message: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")

        if let sheetWindow = window ?? NSApp.keyWindow {
            alert.beginSheetModal(for: sheetWindow) { _ in }
        } else {
            alert.runModal()
        }
    }

    private func commitSettings() {
        settings.save()
        onSettingsChanged?(settings)
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let reader = NetworkStatsReader()
    private let cpuReader = CPUUsageReader()
    private let memoryReader = MemoryUsageReader()
    private let calculator = RateCalculator()
    private let formatter = ByteRateFormatter()
    private let systemFormatter = SystemMetricFormatter()

    private let uploadMenuItem = NSMenuItem(title: "上行: 0 B/s", action: nil, keyEquivalent: "")
    private let downloadMenuItem = NSMenuItem(title: "下行: 0 B/s", action: nil, keyEquivalent: "")
    private let cpuMenuItem = NSMenuItem(title: "CPU: 0.0%", action: nil, keyEquivalent: "")
    private let memoryMenuItem = NSMenuItem(title: "内存: --", action: nil, keyEquivalent: "")
    private let fanMenuItem = NSMenuItem(title: "风扇: 系统自动", action: nil, keyEquivalent: "")
    private let interfaceMenuItem = NSMenuItem(title: "活跃接口: 0", action: nil, keyEquivalent: "")

    private var timer: Timer?
    private var settings = AppSettings.load()
    private var settingsWindowController: SettingsWindowController?
    private var currentUploadText = "0 B/s"
    private var currentDownloadText = "0 B/s"
    private var currentCPUPercent: Double = 0
    private var currentMemoryUsage = MemoryUsage(usedBytes: 0, totalBytes: ProcessInfo.processInfo.physicalMemory, percentUsed: 0)
    private let statusMeterView = StatusBarMeterView()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureStatusItem()
        configureMenu()
        updateRate()
        restartTimer()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else {
            return
        }

        button.toolTip = "Network Monitor"
        button.title = ""
        button.attributedTitle = NSAttributedString(string: "")
        button.image = nil
        button.imagePosition = .noImage
        button.setButtonType(.momentaryChange)

        if statusMeterView.superview == nil {
            statusMeterView.frame = button.bounds
            statusMeterView.autoresizingMask = [.width, .height]
            button.addSubview(statusMeterView)
        }

        applyStatusButtonAppearance()
    }

    private func configureMenu() {
        let menu = NSMenu()
        menu.addItem(uploadMenuItem)
        menu.addItem(downloadMenuItem)
        menu.addItem(cpuMenuItem)
        menu.addItem(memoryMenuItem)
        menu.addItem(fanMenuItem)
        menu.addItem(interfaceMenuItem)
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "设置...",
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 Network Monitor",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(
            withTimeInterval: settings.refreshInterval,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateRate()
            }
        }
        timer?.tolerance = min(settings.refreshInterval * 0.2, 0.25)
    }

    private func updateRate() {
        let snapshot = reader.read()
        let rate = calculator.update(with: snapshot)

        currentUploadText = formatter.string(from: rate.sentBytesPerSecond)
        currentDownloadText = formatter.string(from: rate.receivedBytesPerSecond)
        currentCPUPercent = cpuReader.readPercent()
        currentMemoryUsage = memoryReader.read()

        applyStatusTitle()
        uploadMenuItem.title = "上行: \(currentUploadText)"
        downloadMenuItem.title = "下行: \(currentDownloadText)"
        cpuMenuItem.title = systemFormatter.cpuMenuString(percent: currentCPUPercent)
        memoryMenuItem.title = systemFormatter.memoryMenuString(currentMemoryUsage)
        fanMenuItem.title = "风扇: 系统自动 (当前版本不调节)"
        interfaceMenuItem.title = "活跃接口: \(rate.interfaceCount)"
    }

    private func applySettings(_ newSettings: AppSettings) {
        guard settings != newSettings else {
            return
        }

        settings = newSettings
        applyStatusButtonAppearance()
        restartTimer()
    }

    private func applyStatusButtonAppearance() {
        applyStatusTitle()
    }

    private func applyStatusTitle() {
        let lines = statusLines()
        statusItem.length = StatusBarMeterView.preferredWidth(lines: lines, showsIcon: settings.showsStatusIcon)
        statusMeterView.update(
            lines: lines,
            showsIcon: settings.showsStatusIcon
        )
    }

    private func statusLines() -> [String] {
        let upload = formatter.fixedWidthStatusString(from: currentUploadText)
        let download = formatter.fixedWidthStatusString(from: currentDownloadText)
        let cpu = systemFormatter.cpuStatusString(percent: currentCPUPercent)
        let memory = systemFormatter.memoryStatusString(percent: currentMemoryUsage.percentUsed)

        if settings.showsNetworkInStatusBar {
            if settings.showsCPUInStatusBar || settings.showsMemoryInStatusBar {
                var systemParts: [String] = []
                if settings.showsCPUInStatusBar {
                    systemParts.append(cpu)
                }
                if settings.showsMemoryInStatusBar {
                    systemParts.append(memory)
                }

                return [
                    "↑ \(upload) ↓ \(download)",
                    systemParts.joined(separator: " ")
                ]
            }

            return [
                "↑ \(upload)",
                "↓ \(download)"
            ]
        }

        var lines: [String] = []
        if settings.showsCPUInStatusBar {
            lines.append(cpu)
        }
        if settings.showsMemoryInStatusBar {
            lines.append(memory)
        }

        return lines.isEmpty ? ["Network Monitor"] : lines
    }

    @objc private func openSettings(_ sender: Any?) {
        if settingsWindowController == nil {
            let controller = SettingsWindowController(settings: settings)
            controller.onSettingsChanged = { [weak self] newSettings in
                self?.applySettings(newSettings)
            }
            settingsWindowController = controller
        }

        settingsWindowController?.showWindow(sender)
    }
}

@main
private enum NetworkMonitorApplication {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
