import Foundation

/// Nome dell'utente del Mac mostrato nell'app. Con `-archivio-prova` è un nome neutro, così prove e schermate restano anonime.
nonisolated enum UserName {
    static let full: String = CommandLine.arguments.contains("-archivio-prova") ? "Studente" : NSFullUserName()
    static var first: String? { full.split(separator: " ").first.map(String.init) }
}
