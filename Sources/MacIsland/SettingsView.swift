import Combine
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store = PrefStore.shared
    @ObservedObject var claude: ClaudeUsage
    @State private var trusted = AXIsProcessTrusted()
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    private let poll = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView {
            look.tabItem { Label("Look", systemImage: "paintpalette.fill") }
            island.tabItem { Label("Island", systemImage: "capsule.fill") }
            claudeTab.tabItem { Label("Claude", systemImage: "asterisk") }
            notifications.tabItem { Label("Notifications", systemImage: "bell.badge") }
            lock.tabItem { Label("Lock Screen", systemImage: "lock.fill") }
            topBar.tabItem { Label("Top Bar", systemImage: "menubar.rectangle") }
        }
        .frame(width: 560, height: 520)
        .onReceive(poll) { _ in trusted = AXIsProcessTrusted() }
    }

    @ViewBuilder private var permission: some View {
        if !trusted {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("One permission is missing", systemImage: "hand.raised.fill").font(.headline)
                    Text("Without it the Mac's own volume and brightness pop-ups appear as well, and notifications do not reach the island. MacIsland reads volume and brightness keys and notification banners only. Nothing leaves your Mac.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Show me how…") {
                        AccessGuide.shared.show()
                    }
                }
            }
        }
    }

    private var look: some View {
        Form {
            permission
            Section("Colour") {
                HStack(spacing: 10) {
                    ForEach(IslandLook.allCases) { l in
                        let on = store.p.islandLook == l
                        Button { store.p.islandLook = l } label: {
                            VStack(spacing: 5) {
                                Capsule().fill(LinearGradient(colors: l.colors(store.p).map(\.color), startPoint: .leading, endPoint: .trailing))
                                    .frame(width: 54, height: 24)
                                    .padding(3).overlay(Capsule().stroke(on ? Color.accentColor : .clear, lineWidth: 2))
                                Text(l.title).font(.caption).fontWeight(on ? .semibold : .regular)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                if store.p.islandLook == .custom {
                    ColorPicker("Left colour", selection: color(\.islandColor), supportsOpacity: false)
                    ColorPicker("Right colour", selection: color(\.islandColor2), supportsOpacity: false)
                }
                Toggle("Glow and outline", isOn: $store.p.islandGlow)
                Picker("Shape", selection: $store.p.islandPill) {
                    Text("Pill").tag(true)
                    Text("Joined to the notch").tag(false)
                }
            }
            Section {
                Toggle("Always show the island", isOn: $store.p.alwaysShow)
                if store.p.alwaysShow, store.p.claudePill, store.p.claudePlace == .island {
                    Text("The island shows your Claude usage. To choose something else here, move it out of the island in the Claude tab.").foregroundStyle(.secondary)
                } else if store.p.alwaysShow {
                    Picker("Left side", selection: $store.p.restLeft) { ForEach(RestItem.allCases) { Text($0.title).tag($0) } }
                    Picker("Right side", selection: $store.p.restRight) { ForEach(RestItem.allCases) { Text($0.title).tag($0) } }
                    if store.p.restLeft == .text || store.p.restRight == .text {
                        TextField("My text or emoji", text: Binding(get: { store.p.restText }, set: { store.p.restText = String($0.prefix(8)) }))
                    }
                }
            } header: { Text("When nothing is happening") } footer: {
                Text("Turned off, the island hides in the notch until you point at it or something happens.")
            }
        }.formStyle(.grouped)
    }

    private var island: some View {
        Form {
            permission
            Section("Show on the island") {
                Toggle("Music and video", isOn: $store.p.showMedia)
                Toggle("Volume", isOn: $store.p.showVolume)
                Toggle("Brightness", isOn: $store.p.showBrightness).disabled(!trusted)
                Toggle("Charger and low battery", isOn: $store.p.showBattery)
                Toggle("Sound output changes", isOn: $store.p.showDevices)
            }
            Section("Behaviour") {
                Toggle("Open when the pointer is on the notch", isOn: $store.p.expandOnHover)
                Toggle("Replace the system volume and brightness pop-ups", isOn: $store.p.replaceSystemHUD).disabled(!trusted)
                Toggle("Start at login", isOn: Binding(get: { atLogin }, set: setLogin))
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
        }.formStyle(.grouped)
    }

    private var claudeTab: some View {
        Form {
            Section {
                Toggle("Always show Claude usage", isOn: $store.p.claudePill)
                if store.p.claudePill {
                    Picker("Show", selection: $store.p.claudeShow) { ForEach(ClaudeShow.allCases) { Text($0.title).tag($0) } }
                    Picker("Place", selection: $store.p.claudePlace) { ForEach(ClaudePlace.allCases) { Text($0.title).tag($0) } }
                    Toggle("Show it on the lock screen too", isOn: $store.p.claudeOnLock).disabled(!store.p.lockScreen)
                }
            } footer: {
                Text("The first number is the 5 hour limit, the second is the week. A number turns yellow from 80%, and fades when the numbers are over 20 minutes old.")
            }
            if store.p.claudePill {
                Section {
                    ForEach(claude.limits) { l in
                        LabeledContent(l.name) {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(l.used(at: Date()))% used")
                                if let r = l.resets, r > Date() {
                                    Text("Resets \(r.formatted(.dateTime.weekday(.abbreviated).hour().minute()))").font(.caption)
                                }
                            }
                        }
                    }
                    if let problem = claude.problem { Text(problem).foregroundStyle(.red) }
                    Button("Update now") { claude.refresh() }
                } header: { Text("Your limits") } footer: {
                    if let u = claude.updated { Text("Updated at \(u.formatted(date: .omitted, time: .shortened)). Claude Code checks every 5 minutes and it uses no tokens.") }
                }
            }
        }.formStyle(.grouped)
    }

    private var notifications: some View {
        Form {
            permission
            Section {
                Toggle("Show notifications on the island", isOn: $store.p.showNotifications)
                Toggle("Hide the message text", isOn: $store.p.hideNotificationText)
                LabeledContent("Stay for \(Int(store.p.notificationSeconds)) seconds") {
                    Slider(value: $store.p.notificationSeconds, in: 2...12, step: 1).frame(width: 200)
                }
            } footer: {
                Text("The island copies banners that macOS shows, so apps set to “None” in System Settings, and anything silenced by Focus, do not appear.")
            }.disabled(!trusted)
        }.formStyle(.grouped)
    }

    private var lock: some View {
        Form {
            Section {
                Toggle("Show the island on the lock screen", isOn: $store.p.lockScreen)
                Toggle("Show music and controls there", isOn: $store.p.lockScreenMedia).disabled(!store.p.lockScreen)
            } footer: {
                Text("Works when you lock your Mac, not on the login screen after a restart. Notifications are never shown there. Press Control-Command-Q to try it.")
            }
        }.formStyle(.grouped)
    }

    private var topBar: some View {
        Form {
            Section("Background") {
                Picker("Style", selection: $store.p.barFill) { ForEach(BarFill.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented)
                Picker("Shape", selection: $store.p.barShape) { ForEach(BarShape.allCases) { Text($0.title).tag($0) } }
                if store.p.barFill != .off {
                    ColorPicker(store.p.barFill == .gradient ? "Left colour" : "Colour", selection: color(\.barColor), supportsOpacity: false)
                    if store.p.barFill == .gradient { ColorPicker("Right colour", selection: color(\.barColor2), supportsOpacity: false) }
                    LabeledContent("Strength") { Slider(value: $store.p.barOpacity, in: 0.1...1).frame(width: 200) }
                    Toggle("Shadow", isOn: $store.p.barShadow)
                }
                Toggle("Border", isOn: $store.p.barBorder)
                if store.p.barBorder { ColorPicker("Border colour", selection: color(\.barBorderColor)) }
            }
            Section("Extra items") {
                Toggle("Song title", isOn: $store.p.barSongTitle)
                Toggle("CPU and memory use", isOn: $store.p.barStats)
            }
        }.formStyle(.grouped)
    }

    private func color(_ path: WritableKeyPath<Prefs, RGBA>) -> Binding<Color> {
        Binding(get: { store.p[keyPath: path].color }, set: { store.p[keyPath: path] = RGBA($0) })
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}
