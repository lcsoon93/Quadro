# Formato e protocollo

Numeri little-endian salvo dove indicato (BE = big-endian).

## File `.bin`

Intestazione, 24 byte:

| Offset | Dim. | Contenuto |
| --- | --- | --- |
| 0 | 4 | Identificatore: `FE FF FF FF` per i quadranti personalizzati |
| 4 | 4 | Lunghezza di ciò che segue l'intestazione |
| 8 | 4 | CRC32 di ciò che segue l'intestazione |
| 12 | 2+2 | Larghezza e altezza dello schermo |
| 16 | 3 | `00 01 FF` |
| 19 | 1 | Versione: 1 grezzo, 2 RLE per righe, 3 e 4 LZ4 |
| 20 | 1 | Numero di elementi (versioni 3 e 4), altrimenti `FF` |
| 21 | 3 | `FF FF FF` |

Seguono una voce da 24 byte per elemento, in ordine di tipo, poi `00 00`, poi le immagini:

| Offset | Dim. | Contenuto |
| --- | --- | --- |
| 0 | 2 | Tipo (vedi `BlockType`) |
| 2 | 2 | Larghezza |
| 4 | 4 | Posizione della prima immagine, dall'inizio del file |
| 8 | 2 | Altezza |
| 10 | 2+2 | X, Y (per le lancette: il perno) |
| 14 | 2 | Velocità animazione |
| 16 | 1 | Numero di immagini |
| 17 | 1 | 0 = nero trasparente |
| 18 | 3 | 0 |
| 21 | 3 | Solo lancette: lunghezza, distanza punta-perno, larghezza |

Immagini:

- **1**: RGB565 BE.
- **2**: RGB565 BE compresso per righe: totale (4 byte), offset di ogni riga (4 byte l'uno), record `[n][ripetizioni][n pixel]`. Lancette e cifre singole restano grezze.
- **3 e 4**: 20 byte di metadati, poi un blocco LZ4 con pixel RGB565 oppure ARGB6666.

Le cifre sono strisce da 14 immagini: `- . / 0 1 2 3 4 5 6 7 8 9 :`. I giorni sono 7 immagini per il cinese e 7 per le altre lingue, da domenica.

## Bluetooth

| Servizio | Scrittura | Notifiche | Uso |
| --- | --- | --- | --- |
| `55FF` | `33F1` | `33F2` | Comandi |
| `56FF` | `34F1` | `34F2` | Dati |

- `26 01` → `26 01 <numero BE32> <larghezza BE16> <altezza BE16> <tipo schermo> <peso massimo BE32> <formato> …`
- `26 02` → `26 02`: pronto a ricevere
- `27 <indice BE16> <dati>` su `34F1`; a ogni 4 KB l'orologio risponde `26 03 04`
- 500 ms dopo l'ultimo pacchetto, `26 03 00` → `26 03 00` riuscito, `01` checksum errato, `02` troppo grande, `03 <indice BE16>` ripeti da quel pacchetto

## Si può leggere un quadrante dall'orologio?

Non con i comandi conosciuti. `26 01` restituisce solo il numero del quadrante, e resta uguale anche dopo l'invio di un quadrante personalizzato. A `26 0A` (parametri del quadrante con foto) l'S10 non risponde. Il canale di aggiornamento firmware (`D0FF`, `6287`) è di sola scrittura e può rendere inutilizzabile l'orologio: Quadro non lo usa. Per questo la pagina conserva una copia dell'ultimo file inviato.
