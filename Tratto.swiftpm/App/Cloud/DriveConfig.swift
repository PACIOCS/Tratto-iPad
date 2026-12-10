import Foundation

/// Configurazione di Google Drive: l'unico punto in cui sta l'identità dell'app presso Google.
///
/// Serve un ID client OAuth 2.0 di tipo **iOS** (nessun client secret) creato nello **stesso progetto Google Cloud**
/// del client Android, con bundle id `dev.paciocs.tratto`: così l'iPad vede la stessa cartella «Tratto» e gli
/// stessi backup del tablet Android (lo scope drive.file dà accesso ai file creati dalle app dello stesso progetto).
/// Finché `clientID` è vuoto la sezione Google Drive delle impostazioni dice che non è configurato.
enum DriveConfig {
    /// Esempio: "1234567890-abcdefg.apps.googleusercontent.com".
    static let clientID = "239342850499-kg6qgef7nbsnhv6qrhg315rt9jo4op9i.apps.googleusercontent.com"

    /// Permesso richiesto: solo i file creati da Tratto.
    static let scope = "https://www.googleapis.com/auth/drive.file"

    static var isConfigured: Bool { clientID.hasSuffix(".apps.googleusercontent.com") }

    /// Schema invertito del client ID ("com.googleusercontent.apps.<id>"): Google rimanda qui dopo l'accesso.
    /// Non va registrato nell'Info.plist: ASWebAuthenticationSession lo intercetta da sé.
    static var callbackScheme: String {
        clientID.split(separator: ".").reversed().joined(separator: ".")
    }

    static var redirectURI: String { callbackScheme + ":/oauth2redirect" }
}
