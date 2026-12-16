import SwiftUI

struct SettingsView: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Toggle("Include hidden media when opening folders", isOn: $settings.includeHiddenMedia)
        }
        .formStyle(.grouped)
        .frame(width: 440)
    }
}
