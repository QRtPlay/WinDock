import SwiftUI
import AppKit

struct WindowListView: View {
    @EnvironmentObject var wm: WindowManager
    @State private var query: String = ""
    @State private var selectedScope: Scope = .allApps
    
    enum Scope: String, CaseIterable, Identifiable {
        case allApps = "All apps"
        case frontApp = "Front app"
        var id: String { rawValue }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Search windows…", text: $query)
                    .textFieldStyle(.roundedBorder)
                
                Picker("", selection: $selectedScope) {
                    ForEach(Scope.allCases) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                
                Button {
                    wm.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh")
            }
            
            if !wm.hasAccessibilityPermission {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Permission needed")
                        .font(.headline)
                    Text("Enable Accessibility for WinDock so it can unminimize and focus windows.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    
                    Button("Open Accessibility Settings") {
                        wm.openAccessibilitySettings()
                    }
                }
                .padding(8)
                .background(.thinMaterial)
                .cornerRadius(10)
            }
            
            List {
                ForEach(wm.groupedWindows(filter: query, scope: selectedScope == .frontApp ? .frontOnly : .all), id: \.appPID) { group in
                    Section {
                        ForEach(group.windows, id: \.windowID) { w in
                            Button {
                                wm.activate(window: w)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(nsImage: group.appIcon)
                                        .resizable()
                                        .frame(width: 16, height: 16)
                                    
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(w.title.isEmpty ? "(Untitled)" : w.title)
                                            .lineLimit(1)
                                        
                                        HStack(spacing: 10) {
                                            if w.isMinimizedGuess {
                                                Text("Minimized/hidden")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            if !w.isOnScreen {
                                                Text("Off-screen/other Space")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } header: {
                        HStack(spacing: 8) {
                            Image(nsImage: group.appIcon)
                                .resizable()
                                .frame(width: 16, height: 16)
                            Text(group.appName)
                        }
                    }
                }
            }
            .frame(width: 480, height: 560)
            
            Divider()
            
            Text("Tip: For zero-click use, we’ll add a global hotkey next.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .onAppear {
            wm.checkAccessibility()
            wm.refresh()
        }
    }
    
}
