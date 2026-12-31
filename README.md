# Tresse

Une groovebox native pour Mac : huit pistes, et pour chacune l'un des 24 oscillateurs de **Plaits**, le module de Mutable Instruments.

![La façade](docs/facade.png)

## Installer

macOS 12.3 ou plus récent, Apple Silicon ou Intel. Télécharger le zip de la [dernière version](https://github.com/obareau/tresse/releases/latest) et glisser **Tresse.app** dans Applications.

L'app n'est pas notarisée par Apple : macOS bloque la première ouverture. L'ouvrir une fois, puis Réglages Système → Confidentialité et sécurité → **Ouvrir quand même**. Sous macOS 12 à 14, clic droit → **Ouvrir** suffit.

Au premier lancement, Espace fait jouer un projet de départ.

## Ce qu'elle fait

- **Huit voix Plaits**, compilées depuis le code d'origine d'Emilie Gillet : analogique, FM 6 opérateurs, tables d'ondes, accords, parole, cordes, percussions… HARMONICS, TIMBRE, MORPH, comme sur le module.
- **157 presets**, rangés en onze familles, des kicks aux textures. La touche SONS ouvre le catalogue sur l'écran ; un clic charge et fait entendre. Tes propres sons se gardent dans LES TIENS.
- **Des motifs prêts à jouer** : 28 ensembles pour les huit pistes, de la house au dubstep, et 147 parties pour la piste choisie (kicks, basses, arpèges, accords, rythmes euclidiens…). La touche MOTIFS les ouvre. Un ensemble se charge en NOTES SEULES, ou AVEC SONS ET TEMPO, mélange compris. Les tiens se gardent aussi.
- **Un séquenceur** de 16 motifs, 1 à 64 pas par piste, chaque piste à sa longueur. Par pas : note, force, durée, chance, répétitions, liaison, et des réglages verrouillés.
- **L'écran** : une tresse à huit brins. Chaque brin vibre avec le son de sa piste, chaque perle est un pas.
- **Les effets** : filtre et saturation par piste, écho calé sur le tempo, réverbération (celle de Rings), LFO, et la POMPE, où la piste 1 creuse les autres.
- **Les prises** : WAV 24 bits, 48 kHz, dans `~/Musique/Tresse`.
- **La sortie son** : la carte de ton choix, dans le menu Sortie ou en bas à droite de la façade. Débranchée, elle reprend à son retour. Toujours en stéréo, sur les voies 1 et 2.
- **L'entrée MIDI** : canaux 1 à 8 vers les pistes, les autres vers la piste choisie. Un port « Tresse » est ouvert aux autres apps.

![Le catalogue des motifs](docs/motifs.png)

## Les gestes

| Geste | Effet |
|---|---|
| Clic sur un pas | le pose ou l'ôte ; glisser de côté en pose plusieurs |
| Glisser un pas en hauteur | sa force |
| Clic droit sur un pas | le choisit : le clavier change sa note, les quatre grands réglages se verrouillent dessus |
| Option-clic sur un pas | la piste s'arrête là |
| Clic droit sur une piste ou un motif | semer, décaler, copier, coller, vider |
| Majuscule-clic sur un motif | enchaîne jusqu'à lui |
| ⌘B, ⌘G | parcourir les sons, garder celui de la piste |
| ⇧⌘B, ⇧⌘G | parcourir les motifs, garder celui en cours |
| ⌘↓, ⌘↑ | le suivant, le précédent, dans le catalogue ouvert |
| Espace, Retour | lecture, REC |
| 1 à 8, avec Majuscule | choisir une piste, la rendre muette |
| Rangée du milieu du clavier | le piano ; les deux premières touches du bas changent d'octave |

En REC pendant la lecture, tourner HARMONICS, TIMBRE, MORPH ou DECAY écrit le mouvement dans les pas qui passent.

## À savoir

- Pas de sortie MIDI, pas d'horloge MIDI, pas de prise piste par piste.
- Chaque piste joue une note à la fois ; les accords viennent des oscillateurs ACCORD, CORDES et PUCE.
- Les sons appartiennent au projet, pas au motif : changer de motif garde les mêmes sons.

## Construire

macOS 12.3 ou plus, Command Line Tools (Xcode inutile).

```bash
bash build_app.sh --install
```

Vérifications, sans son :

```bash
T=build/Tresse.app/Contents/MacOS/Tresse
$T --selftest; $T --selftest-presets; $T --selftest-motifs
TRESSE_SUPPORT=$(mktemp -d) $T --selftest-gestes
TRESSE_MUTE=1 $T --selftest-sorties
```

## Licences

MIT ([LICENSE](LICENSE)). Les oscillateurs de Plaits, la réverbération de Rings et stmlib sont d'Emilie Gillet, sous licence MIT aussi, dans `Sources/CTresse/upstream`, sans modification. Sans lien avec Mutable Instruments.
