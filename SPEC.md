# Tratto per iPad e iPhone: regole comuni

Porting in Swift dell'app Android **Tratto 1.1** (repo PACIOCS/Tratto). Il codice Android di riferimento è in
`/private/tmp/claude-501/s/096925224954/scratchpad/android-ref/app/src/main/java/dev/paciocs/tratto/`.
Obiettivo: **stessa grafica, stesse funzioni, stesso comportamento**, adattati bene a iPad (prima di tutto) e iPhone.

## Progetto
- `Tratto.swiftpm` è un pacchetto app di Swift Playgrounds: si apre con Xcode o con Swift Playgrounds sull'iPad.
  Tutti i sorgenti stanno in `Tratto.swiftpm/App/` (un solo modulo, `AppModule`). Niente dipendenze esterne.
- Minimo **iPadOS/iOS 16.0**. Le API più nuove vanno dietro `if #available(iOS 17.5, *)` ecc.
- UI: SwiftUI per schermate e pannelli; UIKit (`UIView`) dove serve controllo fine (tela, input della Pencil).
- Lingua dell'interfaccia e dei commenti: **italiano**, con gli stessi testi dell'app Android.
- Compilazione: non c'è Xcode. Si controlla con `./check.sh` (typecheck via Mac Catalyst, quindi UIKit/SwiftUI/PDFKit/
  PencilKit/AVFoundation/VisionKit ci sono). `./check.sh percorso/file.swift ...` controlla solo `App/Core` + i file dati.
  Il codice **deve passare il controllo** prima di dire che hai finito. Attenzione: ciò che è solo iOS e non Catalyst
  (raro) va dietro `#if !targetEnvironment(macCatalyst)` solo se il typecheck lo richiede.

## File condivisi (in `App/Core`, già scritti, non cambiarli senza motivo; se serve aggiungi, non rompere)
- `Model.swift`: `Item`, `Stroke`, `TextItem`, `ImageItem`, `Page`, `Note`, `Folder`, `PaperColor`, `CGColor.argb`.
  Coordinate in unità pagina (larghezza 1000), colori `ARGB` (UInt32) come su Android.
- `TemplateID.swift`: numeri dei modelli di foglio.
- `Theme.swift`: colori dell'interfaccia (Ui.java), raggi, spaziature, `UIColor(argb:)`, `ThemePref`.

## Chi fa cosa (ognuno tocca solo la sua cartella)
- `App/Ink/`: tela, input Pencil/dito, rendering delle penne, gomme, forme, lazo, righello, laser, lente, annulla/ripeti.
- `App/Paper/`: i 56 modelli di foglio, colori della carta, scelta del foglio (PaperPicker).
- `App/Library/` + `App/Core/Store*.swift` + `App/TrattoApp.swift`: archivio note (compatibile col formato Android),
  libreria con cartelle, impostazioni, note della patch, icone, backup ZIP.
- `App/Editor/`, `App/Media/`: editor (dock, pannelli, pagine, testo, immagini, PDF, audio, scansione). Dopo i primi tre.
- `App/Study/`: strumenti di studio, flashcard, quiz, assistente. Per ultimo.

## Collegamenti tra le parti (per non dipendere da file altrui mentre si lavora in parallelo)
- La tela **non** chiama direttamente i modelli di foglio: espone una closure
  `var drawBackground: ((CGContext, Page, CGRect) -> Void)?` (rect = pagina in unità pagina) che l'editor collega a
  `Templates.draw(...)` della cartella Paper. Idem per lo sfondo PDF.
- La libreria mostra le miniature salvate dall'editor (`thumb.png` nella cartella della nota), non disegna le pagine.

## Apple Pencil e dispositivi (requisito principale)
Deve funzionare con **tutte** le Pencil e **tutti** gli iPad supportati da iPadOS 16+, curando per prima la **Pencil Pro**:
- Pencil Pro (iPadOS 17.5+): **squeeze** (`UIPencilInteraction` `didReceiveSqueeze`) apre la tavolozza rapida vicino alla
  punta (posizione da `hoverPose`); **barrel roll** (`rollAngle`) ruota la punta di stilografica/pennello/evidenziatore;
  **feedback aptico** (`UICanvasFeedbackGenerator`) quando una forma si raddrizza, il lazo si chiude, si aggancia il righello.
- Pencil 2ª gen e Pro: **doppio tocco** secondo la preferenza di sistema (`UIPencilInteraction.preferredTapAction`).
- **Hover** (M2 e successivi, iPadOS 16.1+): anteprima della punta (colore/spessore) sopra il foglio, senza ridisegnare la pagina.
- **Pressione**: Pencil 1ª/2ª gen/Pro sì; **Pencil USB-C no** (force costante): se la forza non varia, spessore dalla velocità.
- Inclinazione (`altitudeAngle`, `azimuthAngle`) per matita e gesso (ombreggiatura di lato).
- Latenza minima: tocchi coalescenti e predetti, tratto in corso disegnato in uno strato a parte.
- Palm rejection: con la Pencil il dito scorre e zooma soltanto. Senza Pencil (iPhone, iPad senza penna) si scrive col dito,
  con un'opzione "Scrivi col dito" nelle impostazioni.
- iPhone: stessa app, layout compatto (dock in basso, pannelli a foglio). Nessuna funzione solo-iPad deve rompere su iPhone.
