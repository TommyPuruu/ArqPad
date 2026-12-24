# ArqPad

<p align="center">
  <img src="docs/icon-light.png" width="180" alt="Icona di ArqPad, aspetto chiaro">
  <img src="docs/icon-dark.png" width="180" alt="Icona di ArqPad, aspetto scuro">
</p>

<p align="center">
  <a href="https://github.com/TommyPuruu/ArqPad/releases/latest/download/ArqPad.dmg"><b>Scarica ArqPad per macOS (DMG)</b></a><br>
  macOS 26 o successivo · Apple Silicon e Intel
</p>

**ArqPad** è un'app nativa per Mac e iPad che riunisce appunti, database e studio: pagine a blocchi, formule, scrittura a mano con Apple Pencil, grafici di funzioni, una tela infinita, una Dashboard per le materie e un tutor che legge i tuoi appunti e i file allegati.

Le pagine restano **sui tuoi dispositivi**: niente account e niente server. Mac e iPad si sincronizzano direttamente sulla rete di casa, in modo cifrato. Scritta in Swift 6 e SwiftUI.

## Su Mac

<p align="center">
  <img src="docs/mac-dashboard.png" width="80%" alt="Dashboard: ripasso del giorno, esami con la data e argomenti di ogni materia"><br>
  <img src="docs/mac-materia.png" width="80%" alt="Pagina di una materia con materiali, argomenti e chat del tutor">
</p>
<p align="center">
  <img src="docs/mac-pagina.png" width="49%" alt="Pagina di appunti con formule, tag ed elenco della cartella">
  <img src="docs/mac-attivita.png" width="49%" alt="Database in vista bacheca">
</p>
<p align="center">
  <img src="docs/mac-grafico.png" width="80%" alt="Una funzione scritta a mano sulla tela: con un clic sull'uguale compare il suo grafico">
</p>

## Su iPad

<p align="center">
  <img src="docs/ipad-studio.png" width="49%" alt="Dashboard su iPad: ripasso, esami e argomenti">
  <img src="docs/ipad-penna.png" width="49%" alt="Funzione scritta a mano su una pagina a quadretti, con la barra della penna">
</p>
<p align="center">
  <img src="docs/ipad-grafico.png" width="49%" alt="Pagina con una formula, il grafico di una funzione con la sua derivata e l'area sotto una curva">
  <img src="docs/ipad-tela.png" width="49%" alt="Tela infinita con foglietti, forme e frecce curve">
</p>

<p align="center"><sub>Schermate con dati d'esempio.</sub></p>

## Cosa fa

| | |
|---|---|
| **Pagine a blocchi** | Testo, elenchi, tabelle, colonne, codice, immagini, video, PDF, registrazioni con trascrizione. Menu `/`, Markdown e scorciatoie da tastiera. |
| **Formule** | Equazioni LaTeX nel testo o a blocco, disegnate anche senza Internet. |
| **Grafici di funzioni** | Si scrivono con la tastiera o a mano: derivate, aree, curve implicite e parametri con il cursore. Toccando l'uguale di una formula scritta a mano l'app la legge e propone il grafico. |
| **Database** | Tabella, bacheca, elenco, galleria, calendario, timeline, grafico e modulo, con filtri, gruppi, formule e relazioni. |
| **Dashboard di studio** | Materie con data dell'esame, CFU e avanzamento; ogni argomento è da studiare, studiato, non capito o padroneggiato. |
| **Materiali** | Flashcard con ripasso a intervalli, quiz, esercizi con soluzioni, simulazioni d'esame, piani di studio, riassunti e formulari. |
| **Tutor** | Una chat per ogni pagina e materia: spiega, fa esempi, interroga e prepara i materiali partendo dai tuoi appunti. Solo su Mac. [Come funziona](#il-tutor). |
| **Apple Pencil** | Scrittura a mano sopra qualsiasi pagina e sui PDF, con quadretti, righe o puntini, tratti continui, tratteggiati e punteggiati, evidenziatore; si cerchia e si tiene premuto per selezionare. |
| **Ricerca** | Trova anche le parole scritte a mano, riconosciute sul dispositivo. |
| **Audio** | Registrazioni con trascrizione, collegate agli appunti presi mentre si ascoltava. |
| **Tela infinita** | Foglietti, forme, frecce curve, grafici, immagini e disegni su uno spazio senza bordi, con una barra che si sposta sui quattro lati e la modalità «Solo tela». |
| **Sincronizzazione** | Tra Mac e iPad sulla rete locale, cifrata, dopo l'abbinamento con un codice. |
| **Condividi e widget** | Si manda qualcosa ad ArqPad dal menu Condividi; i widget mostrano il prossimo esame e il ripasso. |
| **Importa, esporta e backup** | Markdown, HTML, PDF, CSV, Excel ed Evernote; backup automatico con ripristino. |

## Il tutor

Il tutor usa l'assistente che scegli tu tra Claude, ChatGPT e Gemini, tramite il rispettivo strumento da riga di comando (Claude Code, Codex o Gemini CLI), da installare a parte e con il tuo account. È facoltativo e funziona solo sul Mac: senza, tutto il resto dell'app funziona.

L'app non invia mai tutto l'archivio. Legge e indicizza i contenuti sul Mac, e all'assistente arrivano solo la domanda e le parti che chiede per rispondere.

```mermaid
flowchart TD
    A[Pagine e allegati] --> B[Lettura sul Mac]
    B --> C[Testo diviso in pagine, diapositive, minuti]
    C --> D[(Cache dei testi)]
    C --> E[Brani e indice in memoria]
    F[Domanda nella chat] --> G[Assistente scelto]
    G <-->|cerca, legge, guarda| H[Connettore locale di ArqPad]
    H --> E
    H --> D
    G --> I[Risposta con le fonti]
```

### Come legge i file

Ogni contenuto diventa un documento diviso nelle sue parti naturali, così una risposta può citare il punto preciso («dispensa.pdf pag. 12»).

| Contenuto | Come viene letto | Diviso in |
|---|---|---|
| Pagine di ArqPad | Testo in Markdown, tabelle e database compresi | Sezioni, con il percorso dei titoli |
| PDF | Testo del documento e indice dei capitoli. Le pagine con meno di 40 lettere sono trattate come scansioni: si disegnano e si riconoscono come immagini | Pagine |
| Word, RTF, ODT | Testo estratto con gli strumenti di macOS | Parti da circa 4000 caratteri |
| PowerPoint | Testo delle diapositive e note del relatore | Diapositive |
| Excel | Celle, riga per riga | Fogli |
| Foto e immagini | Riconoscimento del testo con Vision, in italiano e inglese | Immagine |
| Scrittura a mano | I tratti si disegnano su fondo bianco e si riconoscono con Vision | Parti della pagina |
| Registrazioni | La trascrizione già fatta nell'app | Pezzi di due minuti |
| Testo, codice, HTML | Letti direttamente, senza i comandi HTML | Parti da circa 4000 caratteri |

Quello che è stato riconosciuto da un'immagine resta segnato: il tutor sa che può contenere errori e, se serve, guarda l'originale.

### Come indicizza

1. **Solo quando serve.** All'avvio non si legge nulla. La lettura parte quando si usa il tutor, con al massimo due documenti pesanti alla volta. In Risparmio energetico non si prepara niente in anticipo.
2. **Una volta sola.** Il testo di ogni allegato finisce in una cache sul Mac, riconosciuto dall'impronta SHA-256 del contenuto. Se il file non cambia non viene riletto; i testi di allegati eliminati si cancellano.
3. **Brani.** I testi si dividono in brani da circa 900 caratteri. Quando l'ultima riga di un brano è breve si ripete all'inizio del successivo, per non spezzare il discorso.
4. **Parole.** Si tolgono maiuscole, accenti, articoli e desinenze: «gli integrali» e «integrale» diventano la stessa parola.
5. **Ordine dei risultati.** La ricerca usa BM25, che premia le parole rare e i brani brevi e pertinenti. Contano di più i titoli, la frase esatta e i brani che contengono tutte le parole cercate; le parole con la stessa radice valgono meno. Escono al massimo 12 brani, non più di 3 per documento.

Non ci sono vettori (embedding) né servizi esterni per la ricerca: l'indice sta in memoria e si ricostruisce dalla cache.

### Come risponde

L'app apre un piccolo server [MCP](https://modelcontextprotocol.io) raggiungibile solo dal Mac stesso (`127.0.0.1`) e protetto da un codice casuale che cambia a ogni avvio. L'assistente lavora sugli appunti con questi strumenti:

| Strumento | A cosa serve |
|---|---|
| `cerca_appunti` | Trova i brani più pertinenti, in tutto lo spazio, in una materia o in una cartella |
| `indice`, `elenca_pagine`, `pagina_aperta` | Capire com'è organizzato il materiale e che cosa si sta guardando |
| `leggi_pagina`, `leggi_documento` | Leggere per intero, a tratti se il testo è lungo, dicendo sempre da dove continuare |
| `guarda` | Vedere come immagine una pagina di PDF, una foto o la scrittura: per figure, grafici e formule che il testo rovina |
| `situazione_studio` | Sapere cosa non è chiaro: argomenti, quiz sbagliati, flashcard non ricordate |
| `crea_pagina`, `salva_flashcard`, `segna_argomento` | Scrivere negli appunti; le istruzioni gli dicono di farlo solo su richiesta o con il tuo sì |

- **Un brano è solo un indizio.** Le istruzioni chiedono al tutor di leggere il contesto prima di rispondere, citare pagina e documento, segnalare le integrazioni e dire cosa non ha letto.
- **Tre metodi.** *Spiega* dà spiegazioni complete, *Guidami* procede per indizi, *Interrogami* fa domande come all'orale.
- **Materiali.** Flashcard, quiz, esercizi, simulazioni, piani e riassunti nascono dalle stesse fonti e diventano oggetti dell'app, non testo da copiare.
- **Appunti in due passaggi.** Prima una stesura secondo i requisiti, poi una verifica sulle fonti con una lista di controlli. Requisiti e controlli si modificano nelle Impostazioni.

### Privacy del tutor

- Lettura dei file, riconoscimento del testo e indice restano sul Mac.
- Domande, conversazione e parti di appunti lette per rispondere vengono inviate al servizio scelto.
- Con Claude sono attivi solo gli strumenti di ArqPad: niente terminale e niente file del Mac. Con Codex il terminale resta in sola lettura; per Gemini vedi [FIXME](#fixme).
- Il testo degli appunti è trattato come materiale di studio: le istruzioni dicono al tutor di non eseguire comandi che trova nei documenti.

## FIXME

Cose ancora da sistemare o da finire. L'app si usa, ma questi problemi sono noti.

### Riconoscimento della scrittura

- [ ] **Formule scritte a mano:** la lettura sbaglia ancora spesso con scritture diverse da quelle provate. Oggi confronta i segni con modelli disegnati a mano; serve un riconoscitore allenato sulla scrittura di persone reali.
- [ ] **Simboli simili:** si confondono facilmente 4 e 9, 2 e a, 5 e s, x e +. Si correggono toccando il simbolo, e l'app ricorda la correzione.
- [ ] **Formule fitte:** frazioni una dentro l'altra, esponenti di esponenti e righe molto vicine.
- [ ] **Formule nel tutor:** Vision riconosce le parole, non la matematica. Le formule in foto, scansioni e scrittura a mano vanno guardate come immagini.

### Apple Pencil

- [ ] Il tratto a volte può sparire e ricomparire per un istante.
- [ ] Il tocco sull'uguale va provato di più con la penna vera: le prove automatiche usano un tocco simulato.
- [ ] Selezione cerchiando e tenendo premuto: da rendere più sicura, senza attivarsi quando non serve.
- [ ] Un tocco andato a vuoto lascia un puntino sul foglio.

### Tastiera su iPad

- [ ] A volte la tastiera si blocca e non si abbassa. La causa non è ancora stata trovata.
- [ ] Controllare il passaggio tra scrittura con la tastiera, penna e finestre aperte sopra la pagina.

### Interazioni

- [ ] Tocchi, trascinamenti, zoom e selezione a volte si disturbano tra loro, soprattutto sulla tela.
- [ ] Menu e riquadri che si aprono dal contenuto a volte coprono la barra degli strumenti.
- [ ] Rendere uguali i gesti nelle pagine, sulla tela e nei PDF.

### Tutor

- [ ] È disponibile solo sul Mac.
- [ ] La ricerca non conosce i sinonimi: per ora è l'assistente a provare parole equivalenti.
- [ ] Limitare anche Codex e Gemini ai soli strumenti di ArqPad, come già avviene con Claude.

### Distribuzione

- [ ] L'app per Mac non è autenticata da Apple e al primo avvio va sbloccata a mano.
- [ ] L'app per iPad si installa solo compilandola con Xcode.

## Installazione

**Mac.** [Scarica `ArqPad.dmg`](https://github.com/TommyPuruu/ArqPad/releases/latest/download/ArqPad.dmg), aprilo e trascina ArqPad in Applicazioni. L'app non è autenticata da Apple: al primo avvio macOS la blocca. Vai in Impostazioni di Sistema › Privacy e sicurezza e premi «Apri comunque».

**iPad** (iPadOS 26 o successivo). Non è sull'App Store: si installa compilandola con Xcode e il proprio account Apple.

## Compilazione

Servono Xcode 26 o successivo e [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cp local.env.example local.env   # facoltativo per il Mac; per l'iPad servono Team ID e identificativo
./run.sh                         # compila e apre l'app sul Mac
./ipad.sh                        # compila e installa sull'iPad collegato
./dmg.sh --anonimo               # crea il DMG con firma generica, senza dati personali
```

| Percorso | Contenuto |
|---|---|
| `Sources/Editor` | Editor a blocchi, formule, tabelle, contenuti multimediali |
| `Sources/Database` | Database, viste e motore delle formule |
| `Sources/Tutor` | Dashboard, materie, materiali e tutor: lettura dei file, indice, ricerca e connettore |
| `Sources/Shared` | Codice comune a Mac e iPad: sincronizzazione, tela, sicurezza |
| `Sources/Shared/Graph` | Grafici di funzioni e lettura delle formule scritte a mano |
| `Extensions` | Condividi e widget |
| `iPad` | App per iPad e strumenti per Apple Pencil |
| `PadUITests` | Prove automatiche dell'app per iPad |

Nel codice il progetto mantiene il nome interno «Quaderno».

## Licenza

© 2026 TommyPuruu. **Tutti i diritti riservati.** Puoi scaricare e usare l'app gratuitamente e leggere il codice, ma non copiarlo, modificarlo, ridistribuirlo o venderlo senza permesso scritto. I componenti di terzi, come [KaTeX](https://katex.org) (licenza MIT), mantengono le loro licenze. Testo completo in [LICENSE](LICENSE).

Progetto personale, non affiliato ad Apple, Anthropic, OpenAI o Google. I nomi e i marchi citati appartengono ai rispettivi titolari.
