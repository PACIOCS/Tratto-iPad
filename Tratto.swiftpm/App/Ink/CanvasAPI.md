# CanvasView: API per l'editor

`CanvasView` (UIView, `App/Ink`) è la tela dell'editor. Coordinate pagina come in `Core` (larghezza 1000), colori `ARGB`.
Tutto va usato dal thread principale.

## Collegare una nota

```swift
let canvas = CanvasView()
canvas.drawBackground = { ctx, page, rect in Templates.draw(...) }   // modello o PDF, vedi sotto
canvas.textGrid  = { page in Templates.lineGrid(...) }              // (top, step) delle righe, o nil
canvas.textZones = { page in Templates.zones(...).map { CanvasView.TextZone(rect:lineTop:step:) } }
canvas.setNote(note)                 // note.pages già caricato; azzera cronologia e cache
canvas.setInitialView(savedView)     // [centroX, centroY, zoomRelativo] salvato con viewState(), o nil
canvas.setTopInset(altezzaPannelliInAlto)
...
let v = canvas.viewState()           // alla chiusura: da salvare per riaprire nello stesso punto
```

- `drawBackground: ((CGContext, Page, CGRect) -> Void)?` — disegna modello del foglio o pagina PDF **sopra la carta**
  (la tela ha già riempito `page.paper` e la grana delle carte scure: non riempire di nuovo la carta).
  Contesto in unità pagina, asse y in basso, già ritagliato. `rect` = zona da disegnare (una tessera: per le pagine
  normali si può disegnare tutta la pagina; per la lavagna, enorme, va disegnata solo `rect`, come
  `Templates.drawRegion`). Viene chiamata dal thread principale. Cambiarla ridisegna tutto.
- Dopo aver cambiato modello/carta/PDF di una pagina: `page.touch()` + `canvas.refresh()`. Dopo aver toccato
  `note.pages` (gestione pagine fatta da fuori, cambio lavagna/orizzontale): `canvas.refresh()`; per verticale↔
  orizzontale o lavagna `canvas.resetView()`, dopo la conversione in lavagna `canvas.centerWhiteboard()`.

## Strumento corrente e opzioni (proprietà)

| proprietà | tipo | note |
|---|---|---|
| `tool` | `CanvasView.Tool` | `.pen .highlighter .eraser .lasso .text .laser` |
| `penColor`, `penStyle`, `penWidth` | `ARGB`, `UInt8` (`Stroke.Style.*`), `CGFloat` | 10 penne |
| `hlColor`, `hlWidth`, `hlStraight` | | evidenziatore (sempre sotto l'inchiostro; tenendo ferma la penna diventa dritto) |
| `eraserMode`, `eraserSize` | `.partial .stroke .highlighter`, punti schermo | |
| `lassoRect` | `Bool` | lazo a rettangolo / libero |
| `shapeAuto` | `Bool` | forme a fine tratto senza tenere ferma la penna |
| `laserColor` | `ARGB` | |
| `textSize`, `textStyle`, `textFree` | | nuove caselle di testo; `textFree` ignora le zone del modello |
| `shapeHoldMs` | `Int` | attesa a penna ferma per la forma (600) |

Impostazioni: `palmRejection`, `fingerMode` (`.auto .draw .navigate`; in auto il dito scrive finché non si vede la
Pencil e se il sistema non chiede "solo Pencil"), `pressureOn`, `pressureCurve` (0 morbida, 1, 2 dura), `smoothing`
(0…100), `gestureUndo` (due dita = annulla, tre = ripeti), `haptics`, `hoverPreview`, `autoAddPages`, `eraserReturns`,
`barrelRoll`, `tiltShading`, `invertPages` (modalità scura delle pagine), `showTitle`, `stylusSeen`.

## Callback

```swift
onContentChanged: () -> Void            // da salvare
onHistoryChanged: () -> Void            // aggiorna annulla/ripeti (canUndo, canRedo)
onSelectionChanged: (Bool) -> Void      // c'è una selezione: mostra la barra vicino a selectionScreenRect()
onTransformChanged: () -> Void          // zoom/scorrimento (zoomPercent, riposizionare la barra di selezione)
onPageChanged: (current, total) -> Void
onEditText: (pageIndex, TextItem, isNew) -> Void   // strumento Testo: aprire l'editing (vedi sotto)
onTitleTap: () -> Void                  // tocco sul nome della nota sopra la prima pagina
onEraserDone: () -> Void                // con eraserReturns: tornare alla penna
onZoomBoxMoved: () -> Void
onSeek: (recId, timeMs) -> Void         // riproduzione: tocco su un tratto registrato
onSqueeze: (CGPoint?) -> Void           // Pencil Pro: squeeze finito, punto della punta (coordinate tela) se noto
onDoubleTap: (UIPencilPreferredAction, CGPoint?) -> Void   // Pencil 2/Pro: doppio tocco
recordingId: () -> Int32 ; recordingTimeMs: () -> Int32    // registrazione in corso (-1 = no)
```

La tela non decide cosa fanno squeeze e doppio tocco: l'editor guarda `CanvasView.preferredTapAction`,
`CanvasView.preferredSqueezeAction` (iOS 17.5) e mostra tavolozza / cambia strumento. `canvas.haptic(.align, at:)`
dà il feedback nella Pencil Pro se serve anche all'editor.

## Metodi

Vista: `scrollToPage(i)`, `zoomReset()`, `showAllContent()` («Mostra tutti gli appunti»), `zoomPercent`,
`currentPage`, `pageCount`, `scale`, `pageToScreen(page, x, y)`, `screenToPage(point) -> (page, point)?`,
`panBy(dx, dy)`, `setTransform(scale:tx:ty:)`.

Annulla: `undo()`, `redo()`, `canUndo`, `canRedo`, `history` (anche `History.Group` per azioni composte).

Selezione (lazo): `hasSelection`, `selectedItems`, `selectionPage`, `selectedStrokes`, `selectionScreenRect()`,
`deleteSelection()`, `copySelection()`, `cutSelection()`, `paste()`, `CanvasView.hasClipboard`,
`duplicateSelection()`, `recolorSelection(argb)`, `restyleSelection(style)`, `arrangeSelection(front:)`,
`selectAllOnPage()`, `clearSelection()`, `setSelection(page, items)`, `replaceSelectionWithText(text)`.
Spostare, ridimensionare (maniglia in basso a destra; per una casella di testo cambia la larghezza) e ruotare
(maniglia in alto, solo tratti) si fa sulla tela.

Scrittura → testo: `InkRecognizer.recognize(canvas.selectedStrokes) { text, error in canvas.replaceSelectionWithText(text) }`
(Vision; `InkRecognizer.recognizePage` per l'indice di ricerca).

Testo (l'editing lo fa l'editor):
- `onEditText(page, item, isNew)`: per una casella nuova `item` non è ancora nella pagina. L'editor mette
  `item.hidden = true` + `canvas.pageContentChanged(page)` mentre mostra il suo campo di testo, sopra
  `pageToScreen(page, item.x, item.y)` con scala `canvas.scale`, font `Renderer.font(style:size:)` o testo formattato
  `Renderer.attributedText(item, shownColor: canvas.shownColor)`; interlinea `item.lineStep`
  (spostamento `Renderer.lineShift(item)`).
- Alla fine: `canvas.finishText(page, item, isNew:, before: copiaDiPrima)` (aggiunge/rimuove/registra l'annulla).
- `item(at: puntoTela) -> (page, Item)?`, `textItem(at:) -> (page, TextItem)?`, `newTextItem()`,
  `insertTextInZone(zone)` («Scrivi nel modello»), `TextItem.snapToLines(top, step)`, `TextItem.firstBaseline`,
  `Renderer.measure(item)` (aggiorna `measuredHeight`).

Immagini: copiare il file nella cartella della nota, poi `insertImage(file:pixelSize:)` (resta selezionata).

Pagine: `addPageAfter(i, page)`, `deletePage(i)`, `duplicatePage(i)`, `movePage(from, to)`, `clearPage(i)`
(tutte con annulla), `pagesChanged()`, `touchAllPages()`.

Strumenti sulla tela: `setRuler(Bool)` / `rulerOn` (righello: un dito sposta, due ruotano, aggancio a 45°;
scrivendo vicino al bordo il tratto lo segue). Laser: `tool = .laser`.
Finestra di zoom: `let pad = ZoomPadView(canvas: canvas)` (vista dell'editor), `canvas.zoomBoxOn = true`,
`canvas.zoomPage`, `canvas.zoomBox`; `pad.setZoomWidth(units)`, `pad.advance()`, `pad.newLine()`, `pad.back()`,
`pad.moveVertical(±1)`, `pad.autoAdvance`. Un tocco col dito sulla tela sposta il riquadro.

Riproduzione audio: `playback = { stroke in sbiadito? }`, `playbackMode = true`, `playbackTick()` a ogni avanzamento.

Colori: `shownColor(argb)` (come appare sulla pagina corrente: carta scura / modalità scura), `inverted(page)`,
`Renderer.invertColor`, `Renderer.adaptive`.

## Rendering fuori dalla tela (miniature, PDF)

```swift
CanvasView.renderPage(page, in: ctx, scale: s, note: note, background: bg, region: nil, inverted: false)
CanvasView.pageImage(page, note: note, pixelWidth: 400, background: bg, region: nil, inverted: false) -> UIImage?
CanvasView.contentRect(of: page)      // zona scritta (lavagna)
Renderer.invertedForDarkMode(cgImage) // miniature in modalità scura
```
`renderPage` disegna vettoriale (va bene in un contesto PDF di `UIGraphicsPDFRenderer`, asse y in basso);
l'origine della pagina (o di `region`) va nell'origine del contesto.

---

# Note interne

File: `CanvasView.swift` (stato, layout pagine, vista, tessere, display link, laser, righello, render pubblico),
`CanvasView+Input.swift` (tocchi, Pencil, hover, pressione, palm rejection, navigazione, inerzia),
`CanvasView+Edit.swift` (inchiostro, pagine attaccate, gomme, forme, lazo, selezione, testo, immagini, pagine,
annulla), `CanvasLayers.swift` (strato del tratto in corso, righello), `Renderer.swift` (penne, testo, immagini,
filtri della modalità scura, texture uguali ad Android), `ShapeRecognizer.swift`, `History.swift`,
`ZoomPadView.swift`, `InkRecognizer.swift`.

- Cache: ogni pagina è un `CALayer` scalato; dentro tessere bitmap da 512 px per livelli di zoom a mezze ottave e
  un'anteprima a bassa risoluzione. Le tessere si rifanno solo quando cambia `Page.version` (solo la zona toccata se
  la modifica l'ha fatta la tela) e al massimo per ~10 ms a fotogramma; scorrere e zoomare muove soltanto i layer.
- Il tratto in corso (e la selezione mentre si sposta) sta in `LiveInkView`, ridisegnato solo attorno agli ultimi
  punti, con coda fino alla punta e punti previsti.
