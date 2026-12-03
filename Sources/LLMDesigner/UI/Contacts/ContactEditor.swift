import SwiftUI

/// Edits a contact in place of its card: names, any number of numbers, addresses and e-mail addresses, the birthday
/// and the rest. `done` gets the changed contact, or nil when the edit is cancelled.
struct ContactEditor: View {
    let isNew: Bool
    let color: Color
    let done: (Contact?) -> Void
    @State private var draft: Contact
    @State private var birthdayText: String
    @State private var labelsText: String

    init(contact: Contact, isNew: Bool, color: Color, done: @escaping (Contact?) -> Void) {
        self.isNew = isNew
        self.color = color
        self.done = done
        var contact = contact
        // A new card starts with one empty line each, so typing can begin at once.
        if isNew {
            if contact.phones.isEmpty { contact.phones = [ContactValue(label: "mobil", value: "")] }
            if contact.emails.isEmpty { contact.emails = [ContactValue(label: "privat", value: "")] }
        }
        _draft = State(initialValue: contact)
        _birthdayText = State(initialValue: contact.birthday?.german ?? "")
        _labelsText = State(initialValue: contact.labels.joined(separator: ", "))
    }

    private var birthday: ContactBirthday?? {
        let text = birthdayText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return .some(nil) }
        return ContactBirthday(text).map { .some($0) }
    }

    private var result: Contact {
        var contact = draft
        if case .some(let birthday) = birthday { contact.birthday = birthday }
        contact.labels = labelsText.split(separator: ",").map { String($0) }
        contact.normalize()
        return contact
    }

    private var problem: String? {
        if birthday == nil { return "Das Geburtsdatum ist nicht lesbar. Möglich sind „17.05.1990“ oder ohne Jahr „17.05.“." }
        if result.isEmpty { return "Ein Kontakt braucht einen Namen, eine Firma, eine Nummer oder eine E-Mail-Adresse." }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        ContactAvatar(contact: result, color: color, size: 56)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                TextField("Vorname", text: $draft.firstName)
                                TextField("Nachname", text: $draft.lastName)
                            }
                            HStack(spacing: 6) {
                                TextField("Firma", text: $draft.company)
                                TextField("Position", text: $draft.jobTitle)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        Toggle(isOn: $draft.isFavorite) { Image(systemName: draft.isFavorite ? "star.fill" : "star") }
                            .toggleStyle(.button)
                            .help("Favorit")
                    }
                    StudioCard(title: "Telefon", symbol: "phone") {
                        ContactValueEditor(values: $draft.phones, labels: ContactValue.phoneLabels, placeholder: "Nummer", addTitle: "Nummer hinzufügen")
                    }
                    StudioCard(title: "E-Mail", symbol: "envelope") {
                        ContactValueEditor(values: $draft.emails, labels: ContactValue.emailLabels, placeholder: "name@beispiel.de", addTitle: "E-Mail-Adresse hinzufügen")
                    }
                    StudioCard(title: "Adressen", symbol: "house") {
                        ForEach($draft.addresses) { $address in
                            HStack(alignment: .top, spacing: 8) {
                                ContactLabelPicker(label: $address.label, labels: ContactAddress.labels)
                                VStack(spacing: 5) {
                                    TextField("Straße und Hausnummer", text: $address.street)
                                    HStack(spacing: 5) {
                                        TextField("PLZ", text: $address.postalCode).frame(width: 70)
                                        TextField("Ort", text: $address.city)
                                    }
                                    HStack(spacing: 5) {
                                        TextField("Region", text: $address.region)
                                        TextField("Land", text: $address.country)
                                    }
                                }
                                .textFieldStyle(.roundedBorder)
                                removeButton { draft.addresses.removeAll { $0.id == address.id } }
                            }
                        }
                        addButton("Adresse hinzufügen") {
                            draft.addresses.append(ContactAddress(label: draft.addresses.isEmpty ? "privat" : "geschäftlich"))
                        }
                    }
                    StudioCard(title: "Weiteres", symbol: "info.circle") {
                        StudioFormRow(label: "Geburtstag", labelWidth: 84) {
                            TextField("", text: $birthdayText, prompt: Text("TT.MM.JJJJ oder TT.MM."))
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 200)
                        }
                        StudioFormRow(label: "Webseite", labelWidth: 84) {
                            TextField("", text: $draft.website, prompt: Text("beispiel.de"))
                                .textFieldStyle(.roundedBorder)
                        }
                        StudioFormRow(label: "Etiketten", labelWidth: 84) {
                            TextField("", text: $labelsText, prompt: Text("Familie, Verein, Kunde – mit Komma getrennt"))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    StudioCard(title: "Notiz", symbol: "note.text") {
                        TextEditor(text: $draft.notes)
                            .font(.system(size: 12.5))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 70)
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(24)
            }
            Divider()
            HStack {
                if let problem {
                    Text(problem)
                        .font(.system(size: 11.5))
                        .foregroundStyle(isNew && result.isEmpty ? Theme.textTertiary : Theme.danger)
                        .lineLimit(2)
                }
                Spacer()
                Button("Abbrechen") { done(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Anlegen" : "Sichern") { done(result) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func addButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus.circle")
                .font(.system(size: 12))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
    }

    private func removeButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Theme.danger.opacity(0.85))
        }
        .buttonStyle(.plain)
        .help("Entfernen")
        .padding(.top, 4)
    }
}

/// Numbers or e-mail addresses, each with its label.
private struct ContactValueEditor: View {
    @Binding var values: [ContactValue]
    let labels: [String]
    let placeholder: String
    let addTitle: String

    var body: some View {
        ForEach($values) { $value in
            HStack(spacing: 8) {
                ContactLabelPicker(label: $value.label, labels: labels)
                TextField(placeholder, text: $value.value)
                    .textFieldStyle(.roundedBorder)
                Button {
                    values.removeAll { $0.id == value.id }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.danger.opacity(0.85))
                }
                .buttonStyle(.plain)
                .help("Entfernen")
            }
        }
        Button {
            let used = Set(values.map(\.label))
            values.append(ContactValue(label: labels.first { !used.contains($0) } ?? labels.last ?? "", value: ""))
        } label: {
            Label(addTitle, systemImage: "plus.circle")
                .font(.system(size: 12))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
    }
}

/// The usual labels to pick, and the one a file brought along if it is another.
private struct ContactLabelPicker: View {
    @Binding var label: String
    let labels: [String]

    var body: some View {
        Menu {
            ForEach(labels, id: \.self) { choice in
                Button(choice) { label = choice }
            }
        } label: {
            Text(label.isEmpty ? "–" : label)
                .font(.system(size: 11.5))
        }
        .menuStyle(.borderlessButton)
        .frame(width: 104, alignment: .trailing)
    }
}
