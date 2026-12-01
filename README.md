# Resonant · 0.7.3

Das Live-Spektrum lässt sich je Messseite auf 10, 20 oder 30 Bilder pro Sekunde einstellen. Bei fehlenden Audiodaten hält die Anzeige den letzten Pegel und die letzte Kurve. Der Zeitverlauf zeigt neue Messungen oben und Frequenzen von links nach rechts. Die einstellbare Verlaufstiefe reicht von 5 bis 30 Sekunden.

Native SwiftUI-App für Apple Silicon ab macOS 14. Die App verbindet eine kleine Messoberfläche mit einem simulierten Pult. Seit Version 0.4 sind die Core-Audio-Geräteauswahl, ein Live-Eingang mit FFT-Spektrum, eine erste Zweikanal-Laufzeitschätzung und ein Signalgenerator verfügbar. Version 0.7 ergänzt dauerhaft gespeicherte Vergleichskurven und eine erste Zweikanal-H1-Transferfunktion mit Frequenzgang, Phase und Kohärenz. Herstellersteuerung und die tatsächliche Übernahme von Delays in Pulte/Controller sind noch nicht enthalten.

## Design

Die Oberfläche verwendet eine gemeinsame Palette: Hintergrund `#050407`, Blau `#1866cd`, Orange `#e48803`, Weiß `#f6f6f7` und Grau-Braun `#534a46`. Flächen und Abstufungen entstehen durch Transparenz und Mischungen dieser Farben. Die bestehende rote 1-kHz-Referenz und rote Warnanzeigen bleiben funktionale Ausnahmen.

Das bereitgestellte Logo liegt unverändert in `Sources/ResonantApp/Resources/ResonantLogo.png`. Es erscheint in der Seitenleiste und dem Generator. Die Übersicht zeigt nur „Audioanalyse“ und „Dein Messplatz“. Die Kopfzeile der Messseiten enthält nur Zweck, Namen und Ausspielweg. Die Seitenleiste zeigt das Logo mit 144 Punkten Größe; sein Schwarz wird per Screen-Mischung an den gemeinsamen Hintergrund angeglichen. Für Dock und Finder erzeugt `scripts/render-icon.swift` daraus eine abgerundete Kachel mit transparentem Außenabstand und dezentem Schatten. `scripts/build-icon.sh` erzeugt die macOS-Icongrößen; auch das laufende Dock-Symbol nutzt diese abgerundete Variante. Das Build-Skript packt Logo und Icon in die App; die Bildressource wird zusätzlich über Swift Package Manager für `swift run` und Xcode bereitgestellt.

Logos werden direkt aus den 1264 × 1264 Originalpixeln über ImageIO geladen und mit hoher Interpolationsqualität für Retina-Bildschirme skaliert.

Die Aktionen „Generator“ und „Umbenennen“ oben rechts haben gleich große 32 × 32-Punkt-Flächen mit 8 Punkten Abstand. Unter macOS 26 ist der gemeinsame Glas-Hintergrund der Werkzeugleistengruppe deaktiviert, damit der Zwischenraum dieselbe Farbe wie die Titelleiste hat.

Karten, Schaltflächen, Bereichsauswahl und Logo-Rahmen verwenden durchgehende Rundungen im macOS-Stil. Die gemeinsamen Komponenten halten Radien, Abstände sowie gedrückte und deaktivierte Zustände konsistent. Die vorhandene Anpassung an kleine Fenster mit vertikalem Scrollen bleibt erhalten.

## Starten

Mit `./scripts/build-app.sh` lässt sich `Resonant.app` neben dem Quellcodeordner erstellen. Alternativ `Package.swift` in Xcode öffnen oder ausführen:

```sh
swift run Resonant
```

Version 0.7.1 behebt den Aufnahmeabbruch beim MacBook-Mikrofon mit 44,1 kHz und einem vorherigen/default 48-kHz-Gerät.

Keine externen Paketabhängigkeiten. Die App ist lokal ad hoc signiert, nicht für öffentliche Verteilung notarisiert.

## Arbeitsbereiche und Seitenleiste

Übersicht, Messseiten und Signalgenerator befinden sich in **einem gemeinsamen Fenster**. Die linke Seitenleiste bietet „Übersicht“, „Signalgenerator“ und alle angelegten Mikrofone/Systemwege, nach Zweck und Kategorie geordnet. In kleinen Fenstern wird die Seitenleiste eingeklappt; der Schalter links in der Titelleiste blendet sie über dem Inhalt ein. Die Auswahl einer Seite schließt diese kompakte Navigation wieder.

**Feedback Destroyer → Mikrofontyp → Mikrofonseite.** Headsets, Handmikrofone und Lavalier sind vorbereitet. Eigene Mikrofontypen können hinzugefügt und umbenannt werden. Jedes Mikrofon erhält einen eigenen Messzustand.

**Systemtuning → Systemkategorie → Messseite.** Main PA, Fills, Delaylines und Monitore sind vorbereitet. Kategorien und Seiten sind frei benennbar. Ausspielweg/Bus und Messposition sind Planungsangaben, keine echte Hardwarezuweisung.

Neue Seiten werden in der Übersicht angelegt und direkt im gleichen Fenster ausgewählt. Namen, Kategorien, Kanalzuordnungen und geplante Zusatzdelays werden lokal gespeichert; bestehende Daten werden übernommen. Messdaten, gemerkte Laufzeitpunkte und Demo-EQs bleiben während des App-Laufs je Seite im Arbeitsspeicher. Messungen und Generator laufen beim Seitenwechsel weiter, damit die Signalausgabe auch während der Analyse nutzbar ist. Aktive Seiten sind in der Seitenleiste markiert. Solange der Generator läuft, bleibt „Generator stoppen“ in der Titelleiste erreichbar. Beim Schließen des gemeinsamen Fensters stoppen alle Messungen und der Generator.

## Soundkarte auswählen

In jedem Messfenster steht oben **Audioquelle → Eingangsgerät**. Die Liste zeigt alle von macOS erkannten Core-Audio-Eingangsgeräte mit ihren tatsächlichen Namen und Kanalzahlen. Es gibt keine fest eingebauten Herstellerplätze. An-/Abstecken aktualisiert die Liste über Core-Audio-Ereignisse; Kanal- und Sampleratenänderungen werden zusätzlich ungefähr alle zwei Sekunden geprüft.

- Ein angeschlossenes und von macOS erkanntes Focusrite-Interface erscheint automatisch.
- Dante wird über einen installierten Core-Audio-Treiber wie **Dante Virtual Soundcard** verfügbar. Die App implementiert kein eigenes Dante-Netzwerkprotokoll und installiert oder lizenziert DVS nicht.
- Netzwerk-Routing erfolgt weiterhin in **Dante Controller**. Die gewünschten Dante-Signale müssen auf die Empfangskanäle des Macs geroutet sein.
- Jede Messseite kann ein eigenes Core-Audio-Gerät auswählen. Mehrere aktive Seiten desselben Geräts teilen eine Aufnahme-Engine. Der Laufzeitvergleich verlangt zwei Kanäle desselben synchronen Gerätestroms.
- Ein fehlendes oder abgezogenes Gerät wird nicht stillschweigend durch ein anderes ersetzt.

Offizielle Grundlage: [Dante und Core Audio](https://support.getdante.com/hc/en-gb/articles/5502036583583-Which-audio-applications-work-with-Dante-Virtual-Soundcard), [DVS einrichten](https://support.getdante.com/hc/en-gb/articles/5508252629151-Getting-Started-with-Dante-Virtual-Soundcard).

### Live-Spektrum

1. Eingangsgerät wählen.
2. Mikrofon-/Messeingang auswählen.
3. **Eingang starten** klicken und bei der ersten Verwendung den macOS-Audiozugriff erlauben. Während des Starts steht „Eingang wird vorbereitet…“. Die App wartet auf das stabile native Format und einen vollständigen Analyseblock, bevor sie „LÄUFT“ anzeigt.
4. Pegel und FFT-Spektrum beobachten. Eingänge werden nicht an Ausgänge durchgeschleift.

Bei mindestens drei Sekunden ausschließlich digitaler Nullen bleibt der Eingang aktiv und zeigt einen Hinweis. Beim internen MacBook-Mikrofon muss der Deckel geöffnet sein: Apple-Silicon-MacBooks deaktivieren das Mikrofon bei geschlossenem Deckel hardwareseitig ([Apple-Dokumentation](https://support.apple.com/guide/security/hardware-microphone-disconnect-secbbd20b00b/web)). Das ist unabhängig vom behobenen Formatfehler.

Falls die Freigabe fehlt: **Systemeinstellungen → Datenschutz & Sicherheit → Mikrofon → Resonant** prüfen. Es werden keine Audiodateien gespeichert und keine Analysedaten an externe Dienste gesendet.

Die Anzeige nutzt eine 4096-Punkt-FFT mit Hann-Fenster. Logarithmische Anzeigebins bewahren schmale Peaks durch Maximalwertzuordnung. Die Pegel sind digitale dBFS, keine kalibrierten Schalldruckwerte und keine normgerechte Terzband-Energieanalyse. Das RMS-Meter verwendet den letzten Analyseblock. Eine SPL-Kalibrierung ist noch nicht enthalten.

## Gespeicherte Vergleichskurven

Auf jeder Messseite bietet **Vergleichskurven → Kurve speichern** eine benennbare Momentaufnahme. Ein Klick friert die Daten für den Namensdialog ein; der spätere Speichern-Klick verändert den Aufnahmezeitpunkt nicht. Bei Systemmessungen wird eine vorhandene Transferfunktion zusammen mit dem Spektrum gesichert.

Gespeichert werden Rohkurven, Zeitpunkt der Momentaufnahme, Demo-/Live-Kennung, Arbeitsbereich, ursprünglicher Seitenname, Gerät, Kanäle, Samplerate, Bus, Messposition und das tatsächlich verwendete Referenzdelay. Bis zu sechs Kurven je Arbeitsbereich und Demo-/Live-Modus lassen sich gleichzeitig einblenden; sie erscheinen gestrichelt und mit den Farben ihrer Listeneinträge. Kurven anderer Messseiten desselben Arbeitsbereichs sind ebenfalls vergleichbar. Demo und Live werden getrennt dargestellt. Über den Stift kann eine gespeicherte Kurve umbenannt werden.

Die Bibliothek enthält bis zu 100 Kurven und wird atomar unter `~/Library/Application Support/local.resonant.prototype/MeasurementCurves.json` gespeichert. Beim Neustart werden die letzten sechs Kurven eingeblendet. Eine beschädigte oder unbekannte Bibliotheksdatei wird nicht still überschrieben. Es werden keine Audiodateien gespeichert. Vollständiger Projektimport, räumliche Mittelung und Kurvenlöschung sind noch nicht enthalten.

## Transferfunktion

**Systemtuning → Messseite → Transferfunktion** zeigt:

- Frequenzgang relativ zum elektrischen Referenzeingang, in dB (Darstellungsbereich −36 bis +24 dB).
- Phase in Grad, gewickelt von −180 bis +180; Übergänge werden nicht mit senkrechten Linien verbunden.
- Magnitude-Squared-Kohärenz von 0 bis 100 Prozent. Das ist eine frequenzabhängige statistische Schätzung und keine Garantie für eine korrekte Messanordnung.

Für Live-Messungen zwei unterschiedliche Kanäle desselben synchronen Core-Audio-Geräts verwenden: elektrisches Referenzsignal und Messmikrofon. Das gemeinsame Signal muss die interessierenden Frequenzen anregen. Bei fehlender Referenzenergie, Übersteuerung, veralteten Daten oder ungültigem Signal werden keine neuen Transferkurven vorgetäuscht.

Die Implementierung nutzt den H1-Schätzer `mean(conj(X) × Y) / mean(|X|²)` mit 4096-Punkt-Hann-Fenstern und 50 Prozent Überlappung. Pro aktuellem 16.384-Sample-Block werden mindestens drei Welch-Abschnitte gemittelt; bei 0 ms Kompensation sind es sieben. Dies ist eine Mittelung innerhalb des aktuellen Blocks, keine zusätzliche Langzeitmittelung. Die FFT-Abstände betragen ca. 11,7 Hz bei 48 kHz und 23,4 Hz bei 96 kHz. Es werden nur vorhandene FFT-Stützstellen zwischen 20 Hz und 20 kHz angezeigt, keine erfundene Auflösung im Bass. Fehlende Referenzenergie wird bei 60 dB unter dem stärksten Referenzbin ausgeblendet. Frequenzgang und Phase werden zusätzlich bei Kohärenz unter 60 Prozent und außerhalb des jeweiligen Darstellungsbereichs unterbrochen. Mathematische Grundlage der Kohärenzschätzung: [SciPy-Dokumentation zu Welch-Kohärenz](https://docs.scipy.org/doc/scipy/reference/generated/scipy.signal.coherence.html).

**Referenzdelay** zwischen −100 und +100 ms richtet die beiden Signale vor der Fensterung aus. Ein Restsample wird in der Phase berücksichtigt. Positiv bedeutet: Der Messeingang kommt später an. **Gemessene Laufzeit übernehmen** kopiert eine aktuell gültige Laufzeitschätzung; bei zweideutiger Korrelation bleibt die manuelle Eingabe verfügbar. Die Einstellung verändert ausschließlich die Analyse, keinen Audioausgang und keinen Hardware-Delaywert. Das Referenzdelay der Messseite wird lokal gespeichert und beim Wechsel des Eingangsgeräts oder der Kanäle zurückgesetzt. Die aktuelle Grafik und jede gespeicherte Kurve zeigen ihr verwendetes Referenzdelay separat; gespeicherte Phasen werden nicht nachträglich umgerechnet.

Im Demo-Modus kommen RTA und Transferfunktion aus demselben synthetischen Rauschsignal mit einem Tiefpass, Pegelabsenkung und 7,5 ms Verzögerung. **Demo-Laufzeit übernehmen** demonstriert die Phasenkompensation. Dabei wird kein physisches Audiosignal ausgegeben. Die Transferfunktion arbeitet unabhängig vom simulierten 31-Band-EQ.

## Laufzeiten und Quellenvergleich

Im **Systemtuning** zusätzlich zwei verschiedene Eingänge desselben Geräts wählen:

- **Messeingang:** Messmikrofon bzw. zu vergleichendes Signal.
- **Referenzeingang:** elektrisches Referenzsignal zum gleichen Programm-/Testsignal.

Messung starten und ein breitbandiges, hinreichend starkes Signal zuführen. Die App schätzt den Versatz durch normalisierte Kreuzkorrelation. Stille, stark uneindeutige periodische Signale, übersteuerte Signale und zu schwache Korrelation liefern keinen angezeigten Laufzeitwert. Ein einzelner Sinuston ist für diesen Zweck ungeeignet.

**Positiv** bedeutet: Der Messeingang kommt später als die Referenz. **Negativ** bedeutet: Er kommt früher. Die angezeigte Korrelation ist keine Kohärenzmessung. Das Ergebnis enthält akustische und elektronische Laufzeiten; es wird keine reine Schallflugzeit oder Entfernung behauptet.

Die Analyse verwendet bis zu 16.384 Samples. Der Suchbereich ist das Minimum aus ±100 ms und einem Drittel des Analyseblocks, also bei 48 kHz ±100 ms und bei 96 kHz ungefähr ±56,9 ms. Die Auflösung entspricht einem Sample. Dies ist eine erste Schätzung, keine vollständig validierte Systemmessung für jeden Raum und jede Signalart.

### Zwei Lautsprecherwege vergleichen

1. Für jeden Weg ein eigenes Systemfenster öffnen und denselben Geräte-/Referenzkanal auswählen.
2. Jeweils nur den zu messenden Lautsprecherweg aktivieren; auf eine gültige Laufzeit warten.
3. **Messung als Vergleichspunkt merken** klicken.
4. In einem anderen laufenden Messfenster die gemerkte Quelle im Vergleichs-Dropdown auswählen.
5. Das Zeitdelta ablesen. Kommt das aktuelle Signal früher an, lässt sich die Differenz als zusätzliches Delay vormerken.

Vergleichspunkte sind Momentaufnahmen. Sie gelten nur für dieselbe laufende Geräteaufnahme, denselben Referenzkanal und dieselbe Samplerate. Beim Neustart einer vollständig gestoppten Geräteaufnahme oder bei Gerätewechseln werden zugehörige Punkte verworfen. Für den Vergleich die betreffenden Messfenster offen und die Aufnahme aktiv lassen. Nach Änderungen an Routing, Referenz, Abtastrate oder Lautsprecherposition neu messen.

**Zusatzdelay ist aktuell nur Planung.** Der Wert ist manuell einstellbar und wird gespeichert/exportiert. Er verzögert keinen Audioweg in der App und wird noch nicht an ein Pult oder einen Controller gesendet. Negative Zusatzdelays werden nicht vorgeschlagen. Bereits im Gerät gesetzte Delays müssen bei einer späteren Übernahme berücksichtigt werden.

## Signalgenerator

„Signalgenerator“ in der Seitenleiste, das Wellenformsymbol in der Übersicht oder **Generator** auf einer Messseite öffnet die Generatorseite im gleichen Fenster.

1. Ein von macOS erkanntes **Ausgangsgerät** und einen **Ausgangskanal** wählen.
2. **Sinus**, **rosa Rauschen** oder **weißes Rauschen** auswählen.
3. Beim Sinus die Frequenz zwischen 20 Hz und 20 kHz eingeben; sie muss unter der halben tatsächlichen Samplerate liegen.
4. Pegel einstellen. Startwert −40 dBFS, erlaubter Bereich −60 bis −6 dBFS.
5. **Generator starten** klicken. Erst dann erfolgt Tonausgabe auf dem gewählten Kanal; die anderen Ausgangskanäle dieses Renderstroms bleiben stumm.
6. Über **Generator stoppen** ausschalten. Beim Wechsel auf eine andere Seite läuft der Generator weiter. „Generator stoppen“ bleibt in der Titelleiste erreichbar. Beim Schließen des gemeinsamen Fensters stoppt die Ausgabe.

Der Pegel bezeichnet die digitale Spitzenpegelgrenze; Rauschen hat einen geringeren mittleren Pegel. Rosa Rauschen verwendet eine 16-stufige Voss-McCartney-Näherung. Start und regulärer Stopp besitzen eine kurze Pegelrampe. Einstellungen sind während der Ausgabe gesperrt. Es gibt keine automatische Verbindung zwischen Generatorausgang und Referenzeingang: Ein Referenzsignal muss passend physisch, im Pult oder über Netzwerk-Routing zurückgeführt werden. Andere Anwendungen und das externe Pult können unabhängig davon weitere Signale auf ihre Ausgänge geben.

## EQ und rote 1-kHz-Referenz

Der grafische EQ besitzt 31 feste nominale Terzbänder von 20 Hz bis 20 kHz. **Das 1-kHz-Band ist rot**, ebenso die senkrechte 1-kHz-Linie im Spektrum. Diese Markierung ist eine Frequenzorientierung, kein Pegelkalibrator und kein Audio-Referenzeingang.

Die EQ-Anzeige repräsentiert weiterhin das simulierte Pult. Sie ist lesend. Im synthetischen Demo-Modus des Feedback Destroyers können Testpeak-Vorschläge übernommen und zurückgenommen werden. Reale Eingangsaufnahmen lösen derzeit keine automatischen Feedback-Eingriffe aus; dafür muss die Erkennung erst mit echtem Sprach-, Musik- und Feedbackmaterial validiert werden. Live-Spektren zeigen das unbearbeitete Eingangssignal, nicht eine vorgetäuschte Hardware-EQ-Wirkung.

Demo: **Demo** wählen → **Demo starten** → **Testpeak einschalten** → Vorschlag für 2,5 kHz übernehmen → **Rücknahme**. Die Demonstration verwendet −3 dB auf dem nächstliegenden Terzband, maximal −6 dB Eingriffstiefe. Sie ist kein Feedbackschutz für Veranstaltungen.

## Kleine Fenster und Export

Übersicht und Messfenster sind ab 420 × 420 Punkten bedienbar. Bereiche ordnen sich bei geringer Breite untereinander an, EQ-Bänder umbrechen, und bei geringer Höhe ist der Inhalt vertikal scrollbar.

Das Export-Symbol bzw. ⌘S schreibt JSON-Schema 5: Zweck, Live-/Demo-Kennzeichnung, ausgewähltes Gerät und Kanäle, letzter Spektralframe, Delay-Schätzung, geplantes Zusatzdelay, alle 31 EQ-Bänder, Demo-Verlauf und gegebenenfalls die aktuelle Transferfunktion. Gespeicherte Vergleichskurven liegen unabhängig davon in der Bibliothek. Es ist kein Audioexport und kann in dieser Version nicht wieder importiert werden.

## Aufbau

```text
Sources/ResonantCore/
  Workspaces.swift       Kategorien, Mikrofone, Fenster, Audiozuordnung
  Models.swift           Spektren, EQ, Export
  AudioAnalysis.swift    FFT, RMS und normalisierte Kreuzkorrelation
  InputFormatStabilizer.swift Formatprüfung vor dem Eingangsstart
  TransferAnalysis.swift H1, Welch-Kohärenz und Referenzdelay
  SavedTrace.swift       Momentaufnahmen und versioniertes Kurvenarchiv
  SignalGenerator.swift  Sinus und Rauschgeneratoren
  Simulation.swift       Synthetische Quelle
  Analysis.swift         Demo-Peakdetektor
  Device.swift           Geräteprotokoll und simuliertes Pult
Sources/ResonantApp/
  ResonantApp.swift       Gemeinsames App-Fenster
  WorkspaceShell.swift    Seitenleiste und Seitenauswahl
  WorkspaceOverview.swift Übersicht und Namen
  WorkspaceStore.swift   Metadaten und getrennte Sitzungen
  AudioDevices.swift     Geräteerkennung, geteilter Input, begrenzter Ringpuffer
  AudioInputView.swift   Quellen, Kanäle, Laufzeitvergleich, Delay-Planung
  GeneratorView.swift    Ausgangswahl und explizite Tonausgabe
  AppModel.swift         Messablauf je Seite
  ContentView.swift      Spektrum, 31-Band-EQ und 1-kHz-Markierung
  MeasurementCurvesView.swift Vergleichskurven und Transferdiagramme
  TraceStore.swift       Persistente Bibliothek und Sichtbarkeit
  Theme.swift            Gemeinsame Farbpalette und Logo
  Resources/             Original-Logo
```

Der Eingang wird nach einem Gerätewechsel asynchron stabilisiert und mit einem `AVAudioSinkNode` ausdrücklich im nativen Hardwareformat verbunden. Ein veraltetes `outputFormat` des noch unverbundenen Eingangs wird nicht mehr als Aufnahmeformat verwendet. Der Sink ist ein reiner Aufnahmepfad ohne Verbindung zu Lautsprecherausgängen. Parallele Starts desselben Geräts teilen den Öffnungsvorgang.

Core-Audio-Aufnahmen schreiben in einen begrenzten, vorab angelegten Ringpuffer. Der Callback wartet nicht auf den Analyse-Lock; bei ausgelassenen Blöcken wird anhand der Sample-Zeit die Kontinuität zurückgesetzt. FFT und Laufzeitberechnung laufen außerhalb des Audio-Callbacks. Das Live-Spektrum kann mit 10, 20 oder 30 Bildern pro Sekunde aktualisiert werden. Der Zeitverlauf erfasst bis zu fünf Zeilen pro Sekunde und lässt Lücken sichtbar, wenn Audiodaten ausbleiben. Das ist noch kein unter allen Last- und Treiberbedingungen validierter Echtzeit-Audio-Unterbau.

`ResonantAudio/GeneratorRenderer.swift` kapselt den Generator-Callback ohne MainActor-Isolation. Er wird ausschließlich vom Audiothread gerendert; die Oberfläche steuert nur Start, Stopp und die Pegelrampe. Dadurch entfällt der in 0.5.1 beobachtete Absturz durch eine Executor-Prüfung auf dem Audiothread.

## Prüfen und bauen

```sh
swift run ResonantChecks
./scripts/build-app.sh
```

Eine Eingangsformat-Regressionsprüfung deckt den Wechsel von 48 auf 44,1 kHz, drei aufeinanderfolgende stabile Beobachtungen und fehlerhafte Formate ab.

Zusätzliche Transfer-/Archivprüfungen kontrollieren bekannte Verstärkung, Polarität, Phase, positive/negative und gebrochene Referenzdelays, unabhängige Signale, stille/schwache/ungültige/übersteuerte Eingänge, schmalbandige Referenzen und persistente Archive einschließlich beschädigter Dateien und unbekannter Schemaversionen.

18 bisherige Kernprüfungen: bisherige EQ-/Katalogprüfungen sowie FFT/Pegel, bekannte positive und negative 10-ms-Versätze, Polarität, uneindeutige/fehlende Signale, nichtnegative Delay-Planung, begrenzte Generatorwerte und gespeicherte Audiozuordnungen.

Zusätzlich prüfen 12 Offline-Renderläufe den tatsächlichen AVAudioSourceNode-Callback auf einem Hintergrundthread: Sinus/rosa/weißes Rauschen, 44,1/48 kHz und Kanal 1/2. Sie kontrollieren Signal, stumme andere Kanäle, Pegelgrenze und Ausblendung, ohne einen Hardwareausgang zu öffnen.

Der Aufnahmeabbruch wurde mit dem eingebauten MacBook-Pro-Mikrofon bei 44,1 kHz reproduziert (veraltetes Clientformat 48 kHz) und nach der Korrektur ein dauerhaft aktiver 44,1-kHz-Eingang geprüft. Bei geschlossenem Deckel enthielt der Stream digitale Nullen. Anschließend wurde auch ein echtes, wechselndes Mikrofonsignal im laufenden Eingang nachgewiesen; der Pegel reagiert und die Messung bleibt aktiv.

Geräte-Dropdowns, Kanalzuordnung und Delay-Eingabe wurden in der App geprüft. Die Rechenverfahren wurden mit synthetischen Audiosamples geprüft. **Focusrite, Dante-Hardware, echte Mehrkanalaufnahmen und die tatsächliche Generator-Tonausgabe sind hier noch nicht an externer Hardware verifiziert.**

Nicht enthalten: Mehrzeitfenster-Transferanalyse, wählbare Glättung/Langzeitmittelung, Messmikrofon-/SPL-Kalibrierung, Mehrpunktmittelung, Sweep-/Impulsantwortworkflow, automatische System-EQ-Korrektur und Herstelleradapter. Die App bleibt ein eigenes kompaktes Messprojekt, kein vollständiger Nachbau von Smaart 9.

Validierung 0.7.2: Release-Build und alle Offline-Prüfungen bestanden. Live-Test mit dem eingebauten MacBook-Pro-Mikrofon: laufende Pegel-/Spektrumanzeige, vollständig gefüllter Zeitverlauf, Scrollen und Pause geprüft. Externe Focusrite-/Dante-Geräte wurden weiterhin nicht physisch geprüft.

Validierung 0.7.3: Release-Build und Offline-Prüfungen bestanden. Fehlende Eingangsblöcke, digitale Stille und die Wiederaufnahme wurden mit simulierten Eingangsdaten geprüft. Die beiden Auswahlmenüs und die Frequenzachse wurden in der App geprüft.
