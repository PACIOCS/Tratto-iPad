# Tratto per iPad e iPhone

App di appunti a mano con Apple Pencil: è il porting in Swift di [Tratto](https://github.com/PACIOCS/Tratto) per Android, con la stessa grafica e gli stessi file. Le note e i backup passano da Android a iPad e viceversa.

## Funzioni
- **Scrittura:** 10 penne, evidenziatore, gomme, forme precise, lazo, righello, laser, lente, annulla e ripeti.
- **Apple Pencil:** pressione, inclinazione e hover. Con la Pencil Pro la squeeze apre una tavolozza rapida, il barrel roll ruota la punta e c'è la vibrazione. Il doppio tocco funziona con la 2ª generazione e la Pro.
- **Fogli e note:** 56 modelli di foglio, lavagna infinita, pagine attaccate, due note affiancate.
- **Media:** testo formattato, immagini, scansione, importazione ed esportazione PDF, audio sincronizzato con la scrittura.
- **Libreria:** cartelle annidate, ricerca anche nella scrittura a mano, backup ZIP e file `.tratto`, Google Drive.
- **Studio:** assistente Gemini (o Apple Intelligence sul dispositivo), flashcard, quiz.
- **Aspetto:** Liquid Glass su iOS e iPadOS 26 e successivi.

## Requisiti
iPadOS o iOS 16 o successivo, su iPad e iPhone.

## Compilare
`Tratto.swiftpm` si apre con **Xcode** sul Mac oppure con **Swift Playgrounds** sull'iPad.
Per controllare il codice senza Xcode c'è `./check.sh`. Le regole comuni del progetto sono in `SPEC.md`.
