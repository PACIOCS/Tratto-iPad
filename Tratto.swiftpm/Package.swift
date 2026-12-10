// swift-tools-version: 5.9

// Tratto per iPad e iPhone. Si apre con Xcode sul Mac oppure con Swift Playgrounds direttamente sull'iPad.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Tratto",
    platforms: [
        .iOS("16.0")
    ],
    products: [
        .iOSApplication(
            name: "Tratto",
            targets: ["AppModule"],
            bundleIdentifier: "dev.paciocs.tratto",
            teamIdentifier: "",
            displayVersion: "1.1",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .pencil),
            accentColor: .presetColor(.blue),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            capabilities: [
                .microphone(purposeString: "Tratto registra l'audio della lezione mentre scrivi."),
                .camera(purposeString: "Tratto usa la fotocamera per scansionare documenti e aggiungere foto alle note."),
                .photoLibrary(purposeString: "Tratto aggiunge alle note le immagini che scegli.")
            ],
            appCategory: .productivity
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "App"
        )
    ]
)
