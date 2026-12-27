# Quadro

App iOS per creare e modificare i quadranti degli orologi compatibili con GloryFit, e inviarli via Bluetooth senza account né server.

Sviluppata per lo smartwatch **S10** (FCC ID `2BEQO-S10`, firmware `V009545`).

> **Stato: la versione web funziona su un S10; l'app iOS non è ancora stata provata.** Formato e protocollo sono coperti da test automatici, ma derivano da ricerche fatte su altri modelli della stessa famiglia. Vedi [Cosa è verificato](#cosa-è-verificato).

## Versione web (senza installare nulla)

Apri `https://lcsoon93.github.io/Quadro/docs/` in **Bluefy** su iPhone: crea, modifica e invia i quadranti dal browser. Il codice è in `docs/`. In un altro browser l'editor funziona, l'invio no.

## Dati letti da un S10

Firmware `RH281LKAMV009545`, schermo 360 × 360, massimo 1 MB, formato 2, servizi `55FF` e `56FF` presenti.

## Cosa fa

- Quattro modelli di partenza: Digitale, Impilato, Analogico, Sport
- Sfondo a tinta unita, sfumato o con una tua foto
- Ora, secondi, data, giorno della settimana (anche in italiano), lancette, testo libero, passi, battito, batteria, calorie
- Trascinamento sul quadrante, colori, caratteri, grandezza
- Importazione di file `.bin` esistenti: sposta, ricolora, nascondi gli elementi e cambia lo sfondo
- Esportazione in `.bin` e invio all'orologio

I quadranti già presenti sull'orologio non si possono scaricare: il protocollo conosciuto non prevede la lettura.

## Installazione

**Con un Mac**

1. `brew install xcodegen`
2. `xcodegen generate && open Quadro.xcodeproj`
3. In *Signing & Capabilities* scegli il tuo team (basta un Apple ID gratuito), collega l'iPhone e premi Run.

**Senza Mac**

Ogni push compila l'app su GitHub. In *Actions*, apri l'ultima esecuzione e scarica `Quadro-ipa`. Il file non è firmato: va firmato e installato con il tuo Apple ID tramite uno strumento come AltStore o Sideloadly. Con un account gratuito la firma dura 7 giorni.

## Primo collegamento

1. Chiudi del tutto GloryFit.
2. In Quadro apri *Orologio* › *Cerca l'orologio* e scegli il tuo.
3. L'app legge dimensioni dello schermo, peso massimo e formato accettato. Se il formato è sconosciuto, l'invio resta bloccato.
4. Se qualcosa non va, *Copia registro* raccoglie i dati utili per capire il problema.

## Cosa è verificato

| Parte | Stato |
| --- | --- |
| Struttura del file, compressione, checksum | Test automatici con dati generati qui |
| Sequenza di invio, conferme, ritrasmissione | Test automatici con orologio simulato |
| Ora, data, giorno, AM/PM e invio su hardware reale | Riportato funzionante da altri su un UAUE T60 (320×380, formato 2) |
| Collegamento e lettura della configurazione su un S10 | Funziona (versione web) |
| Invio a un S10; ora, data, giorno, battito, batteria e passi visibili | Funziona (versione web, 27/12/2026) |
| Lancette, secondi, calorie | Previsti dal formato, **da provare** |

## Sicurezza

L'app usa tre soli comandi sull'orologio, oltre ai pacchetti del quadrante: lettura versione (`A1`), lettura configurazione (`26 01`), invio quadrante (`26 02`, `27`, `26 03`). Non contiene comandi per firmware o cancellazione dati. Resta software sperimentale: lo usi a tuo rischio.

## Struttura

- `FaceKit/`: formato `.bin`, compressione, anteprima e protocollo, in Swift puro. `swift test --package-path FaceKit`
- `App/`: interfaccia SwiftUI, font di sistema, Bluetooth
- `docs/FORMATO.md`: formato e protocollo

## Crediti

Il formato e il protocollo sono stati ricostruiti dalla comunità. Questo progetto si basa sulla documentazione di [GloryDial Studio](https://github.com/coolsteel712/GloryDial-Studio) (GPL-3.0) e di [gloryfit-replacement-android](https://github.com/pauldavid1974/gloryfit-replacement-android). Non è affiliato a GloryFit, UTE o al produttore dell'orologio.

Licenza: GPL-3.0.
