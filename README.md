# ArqPad

<p align="center">
  <img src="docs/icon-light.png" width="180" alt="Icona di ArqPad, aspetto chiaro">
  <img src="docs/icon-dark.png" width="180" alt="Icona di ArqPad, aspetto scuro">
</p>

<p align="center">
  <a href="https://github.com/TommyPuruu/ArqPad/releases/latest/download/ArqPad.dmg"><b>Scarica ArqPad per macOS (DMG)</b></a><br>
  macOS 26 o successivo · Apple Silicon e Intel
</p>

**ArqPad** è un'app nativa per Mac e iPad che riunisce appunti, database e studio: pagine a blocchi, formule, scrittura a mano con Apple Pencil, una tela infinita, una Dashboard per le materie e un tutor che conosce i tuoi appunti.

Le pagine restano **sui tuoi dispositivi**: niente account e niente server. Mac e iPad si sincronizzano direttamente sulla rete di casa, in modo cifrato. Scritta in Swift 6 e SwiftUI.

## Su Mac

<p align="center">
  <img src="docs/mac-dashboard.png" width="80%" alt="Dashboard: ripasso, esami, argomenti e avanzamento delle materie"><br>
  <img src="docs/mac-materia.png" width="80%" alt="Pagina di una materia con materiali, argomenti e chat del tutor">
</p>
<p align="center">
  <img src="docs/mac-pagina.png" width="49%" alt="Pagina di appunti con formule, tag ed elenco della cartella">
  <img src="docs/mac-attivita.png" width="49%" alt="Database in vista bacheca">
</p>

## Su iPad

<p align="center">
  <img src="docs/ipad-studio.png" width="32%" alt="Studio su iPad: riquadri e materie">
  <img src="docs/ipad-penna.png" width="32%" alt="Scrittura a mano sopra la pagina, con i quadretti">
  <img src="docs/ipad-tela.png" width="32%" alt="Tela infinita con foglietti, forme e frecce">
</p>

<p align="center"><sub>Schermate con dati d'esempio.</sub></p>

## Cosa fa

| | |
|---|---|
| **Pagine a blocchi** | Testo, elenchi, tabelle, colonne, codice, immagini, video, PDF, registrazioni con trascrizione. Menu `/`, Markdown e scorciatoie da tastiera. |
| **Formule** | Equazioni LaTeX nel testo o a blocco, disegnate anche senza Internet. |
| **Database** | Tabella, bacheca, elenco, galleria, calendario, timeline, grafico e modulo, con filtri, gruppi, formule e relazioni. |
| **Dashboard di studio** | Materie con data dell'esame, CFU e avanzamento; ogni argomento è da studiare, studiato, non capito o padroneggiato. |
| **Materiali** | Flashcard con ripasso a intervalli, quiz, esercizi con soluzioni, simulazioni d'esame, piani di studio, riassunti e formulari. |
| **Tutor** | Una chat per ogni pagina e materia: spiega, fa esempi, interroga e prepara i materiali partendo dai tuoi appunti. Solo su Mac. |
| **Apple Pencil** | Scrittura a mano sopra qualsiasi pagina, con quadretti, righe o puntini, e cerchia per selezionare. |
| **Tela infinita** | Foglietti, forme, frecce, immagini e disegni su uno spazio senza bordi. |
| **Sincronizzazione** | Tra Mac e iPad sulla rete locale, cifrata, dopo l'abbinamento con un codice. |
| **Importa, esporta e backup** | Markdown, HTML, PDF, CSV, Excel ed Evernote; backup automatico con ripristino. |

### Il tutor

Il tutor usa l'assistente che scegli tu tra Claude, ChatGPT e Gemini, tramite il rispettivo strumento da riga di comando (Claude Code, Codex o Gemini CLI), da installare a parte e con il tuo account. È facoltativo: senza, tutto il resto dell'app funziona. Quando lo usi, le domande e gli appunti che legge per risponderti vengono inviati al servizio scelto.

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
| `Sources/Tutor` | Dashboard, materie, materiali e tutor |
| `Sources/Shared` | Codice comune a Mac e iPad: sincronizzazione, tela, sicurezza |
| `iPad` | App per iPad e strumenti per Apple Pencil |
| `PadUITests` | Prove automatiche della penna |

Nel codice il progetto mantiene il nome interno «Quaderno».

## Licenza

© 2026 TommyPuruu. **Tutti i diritti riservati.** Puoi scaricare e usare l'app gratuitamente e leggere il codice, ma non copiarlo, modificarlo, ridistribuirlo o venderlo senza permesso scritto. I componenti di terzi, come [KaTeX](https://katex.org) (licenza MIT), mantengono le loro licenze. Testo completo in [LICENSE](LICENSE).

Progetto personale, non affiliato ad Apple, Anthropic, OpenAI o Google. I nomi e i marchi citati appartengono ai rispettivi titolari.
