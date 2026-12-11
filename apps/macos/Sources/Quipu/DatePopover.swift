import SwiftUI

extension View {
    func datePopover(
        isPresented: Binding<Bool>, from start: Date, _ components: DatePickerComponents = .date, save: @escaping (Date) -> Void
    ) -> some View {
        popover(isPresented: isPresented) {
            DatePopover(picked: start, components: components) {
                save($0)
                isPresented.wrappedValue = false
            }
        }
    }
}

private struct DatePopover: View {
    @State var picked: Date
    let components: DatePickerComponents
    let save: (Date) -> Void

    var body: some View {
        VStack(spacing: 8) {
            DatePicker("", selection: $picked, displayedComponents: components)
                .datePickerStyle(.graphical)
                .labelsHidden()
            Button(L("Save")) { save(picked) }
                .keyboardShortcut(.defaultAction)
        }
        .padding()
    }
}
