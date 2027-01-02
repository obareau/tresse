# Tresse

Une groovebox native pour Mac : huit pistes, et pour chacune l'un des 24 oscillateurs de **Plaits**, le module de Mutable Instruments, ou un WAV à toi.

![Tresse en pleine lecture](docs/tresse.gif)

## Installer

macOS 12.3 ou plus récent, Apple Silicon ou Intel. Télécharger le zip de la [dernière version](https://github.com/obareau/tresse/releases/latest) et glisser **Tresse.app** dans Applications.

L'app n'est pas notarisée par Apple : macOS bloque la première ouverture. L'ouvrir une fois, puis Réglages Système → Confidentialité et sécurité → **Ouvrir quand même**. Sous macOS 12 à 14, clic droit → **Ouvrir** suffit.

Au premier lancement, Espace fait jouer un projet de départ.

## Ce qu'elle fait

- **Huit voix Plaits**, compilées depuis le code d'origine d'Emilie Gillet : analogique, FM 6 opérateurs, tables d'ondes, accords, parole, cordes, percussions… HARMONICS, TIMBRE, MORPH, comme sur le module.
- **438 presets**, rangés en treize familles, des kicks aux textures. La touche SONS ouvre le catalogue sur l'écran ; un clic charge et fait entendre.
- **Des motifs prêts à jouer** : 170 ensembles pour les huit pistes, du dub au gabber, avec de l'industriel, du dark ambient et du glitch, et 343 parties pour la piste choisie (kicks, basses, arpèges, accords, suites d'accords, voix, rythmes euclidiens…). La touche MOTIFS les ouvre. Chacun arrive avec les sons de son style ; un bouton permet de ne prendre que les notes.
- **Des ensembles vivants** : 34 de ces ensembles, dans la famille VIVANTS, jouent des accords dans la gamme et bougent tout seuls : filtres qui s'ouvrent sur quatre mesures, disto qui monte, sons qui traversent la stéréo. Dark ambient, industriel, glitch, et un peu de house, de dub et de transe.
- **La casse** : deux boutons par piste. BROYER retire des bits et des échantillons, du grain de vieux sampler à la bouillie numérique. BÉGAYER attrape un morceau du son à chaque temps et le répète, de la croche (1/8) au bourdonnement (1/128). Les deux peuvent bouger dans le motif ou suivre un LFO. Vingt ensembles, dans la famille CASSÉS, et vingt sons, dans la famille CASSE, montrent ce qu'on peut en faire.
- **Tes WAV** : glisse un fichier du Finder sur une piste (WAV, AIFF, MP3, M4A, FLAC), ou pose une prise depuis l'étagère. Il joue comme les autres sons : notes, accords, arpégiateur, effets, LFO. DO4 le rend à sa vitesse, les autres notes le transposent. Il se découpe en 2 à 32 tranches, et chaque pas joue la sienne, dont il affiche le numéro. DANS L'ORDRE, À REBOURS et MÉLANGÉES les posent toutes d'un clic. Les grands boutons règlent la découpe, la longueur et la tranche ; ENVERS le retourne, TENUE le fait boucler.
- **CALÉ** : un WAV entier suit le tempo sans changer de hauteur, même si le tempo bouge ou vient de Link. Les coups de batterie restent nets, à leur place. Tresse devine combien de temps dure le fichier ; ÷2 et ×2 corrigent, Majuscule-clic va temps par temps. À l'inverse, TON et les notes changent la hauteur sans changer la durée. Étiré sur 64 temps, un chœur ou un piano devient une nappe.
- **Enregistrer sur une piste** : dans l'écran WAV, choisis l'entrée (une voie de ta carte son, ou le micro), et PRENDRE. En lecture, la prise part à la mesure suivante et dure 1, 2 ou 4 mesures, ou LIBRE ; à l'arrêt, elle part au premier son. Elle arrive sur la piste choisie, calée sur le tempo et prête à découper. Le retard annoncé par la carte est rattrapé ; − et + corrigent le reste, et Tresse s'en souvient pour chaque carte.
- **GRAIN** : le WAV devient un nuage de petits morceaux. FIGÉ tient un instant aussi longtemps que la note : une syllabe, une attaque de piano, un coup de cloche deviennent des nappes. AVANCE traverse le fichier, à sa vitesse ou CALÉ. Les grands boutons règlent la dispersion, la taille des grains (de 10 à 600 ms) et l'endroit, que les LFO et les mouvements peuvent promener.
- **REFONDRE** : une piste, plusieurs, ou tout le motif deviennent un WAV, avec leurs effets, leur écho et leur réverb. Le calcul se fait à part, la musique continue. Le WAV arrive calé sur la piste choisie, les pistes fondues se vident, et le motif sonne pareil ; il ne reste qu'à le découper, l'étirer, le mettre en GRAIN, et recommencer.
- **Les WAV suivent le projet** : « Enregistrer sous » met les WAV dans le projet, qui s'ouvre tel quel sur un autre Mac. Dans la famille WAV, 56 sons et vingt-six ensembles montrent l'idée, faits avec onze WAV enregistrés par Tresse elle-même.
- **MACRO** : un gros bouton qui en tourne plusieurs à la fois. Chaque bouton visé va de sa place à une arrivée qu'on choisit, sur toutes les pistes, et jusqu'au retour de l'écho, à la SALLE, à la POMPE et à la CHAUFFE. Douze macros sont prêtes (MONTÉE, NOYADE, SOUS L'EAU, EFFONDREMENT, SURCHAUFFE…) et s'adaptent aux pistes : un kick et une nappe n'y font pas la même chose. Pour faire la sienne : VISER, puis tourner chaque bouton jusqu'à son arrivée. REC en lecture écrit son tracé dans le motif ; REVIENT le fait retomber à zéro quand on le lâche. GARDER range ta macro dans LES TIENNES, sur le même écran, pour tous tes projets. Douze ensembles, dans la famille MACROS, montrent chacun une macro.
- **La voix** : l'oscillateur VOIX dit 92 mots anglais (couleurs, chiffres, lettres, alphabet radio, vocabulaire de synthé) et des voyelles. Chaque pas peut dire le sien, et l'affiche : clic droit sur le pas, HARMONICS choisit la banque, MORPH le mot. 31 motifs parlés sont fournis.
- **Les tiens** : GARDER CE SON, GARDER LE MOTIF (huit pistes, avec sons, arpégiateurs, gamme et tempo) ou GARDER LA PISTE (une seule, avec son son et son arpégiateur), dans les catalogues ou au clic droit. Ils restent d'un projet à l'autre, dans `~/Library/Application Support/Tresse`.
- **RATTRAPER** : tu joues sans avoir armé REC, et tu trouves quelque chose. ⌘Y pose ta dernière phrase dans le motif. Tresse retient tout ce que tu joues au clavier, à la souris ou en MIDI, sur toutes les pistes. L'écran RATTRAPER montre les phrases, permet de revenir aux précédentes, d'en garder 1, 2 ou 4 mesures, et de remplacer les pas ou de s'y ajouter. En lecture, chaque note retombe là où tu l'as entendue ; à l'arrêt, Tresse cherche le tempo de tes doigts et le ramène au sien.
- **Un séquenceur** de 16 motifs, 1 à 64 pas par piste, chaque piste à sa longueur. Par pas : note, force, durée, chance, répétitions, liaison, et des réglages verrouillés.
- **Les boutons bougent tout seuls** : REC en lecture, puis tourne un bouton de piste, et son mouvement s'écrit dans le motif. Vingt et un réglages par piste peuvent bouger, chacun sur 1, 2 ou 4 mesures, ou la durée de la piste. L'écran MOUVEMENTS montre chaque ligne, et on peut l'y dessiner à la souris. Un bouton qui bouge porte un point orange ; clic droit pour l'effacer.
- **Des variations** : la touche VARIER propose sept versions voisines du motif, dessinées à côté de l'original, avec en orange ce qui change. Un clic les fait entendre à sa place. Les temps forts tiennent et les notes restent dans la gamme ; on choisit la dose (PEU, MOYEN, FORT) et les pistes qui bougent. POSER À CÔTÉ met la variation dans le prochain motif vide : un A et un A′ pour le morceau.
- **La gamme commune** : une tonique et l'un des 18 modes, de MINEUR à HIRAJOSHI, pour toutes les pistes mélodiques. Pas, arpèges, clavier et MIDI jouent la note la plus proche dans la gamme ; les percussions n'y vont jamais, et chaque piste peut rester libre. Les pas ne sont pas réécrits : gamme arrêtée, ils retrouvent leurs notes. D'APRÈS MES PAS devine la gamme des motifs déjà posés.
- **Des accords** : sur une piste, chaque note peut jouer un accord entier, toujours pris dans la gamme. Dix formes, de TRIADE à GRAPPE, cinq dispositions, un égrené comme à la guitare, et une touche par degré de la gamme, avec son nom (LAm7, SOL7…). Avec n'importe quel oscillateur, sauf les percussions ; les notes partent aussi en MIDI.
- **Un accord par pas** : la suite du motif se lit en bas de l'écran ACCORD, LAm9, FA maj7, DO, SOL sus4… Un clic sur l'un d'eux, et la forme, l'étalement et le degré ne changent que pour lui ; COMME LA PISTE le rend. Majuscule-clic choisit un pas vide, pour y poser un accord. Vingt-deux suites dans la famille SUITES et huit ensembles de VIVANTS, de FIN DE SOIRÉE à DIMANCHE MATIN, montrent l'idée.
- **Un égrené par pas** : un accord plaqué, le suivant roulé comme sur une guitare. Un pas choisi, la glissière ÉGRENÉ ne règle que lui, jusqu'à 80 ms d'une note à l'autre ; un clic sur le mot ÉGRENÉ lui rend celui de la piste. Un petit escalier marque les accords égrenés, sur les pas et dans la suite. À écouter : FEU DE CAMP, PLAQUÉ PUIS ROULÉ et BOSSA dans SUITES, NUIT AU REFUGE et BOSSA DE MINUIT dans VIVANTS.
- **PROPOSER** : dans l'écran ACCORD, un bouton écrit une suite d'accords dans ta gamme, et chaque clic en donne une autre. Quatre caractères : SAGE, MÉLANCOLIQUE, TENDU, FLOTTANT. Le rythme de la piste est gardé, un motif d'une mesure en devient quatre, et une piste vide reçoit quatre accords tenus. Avec + BASSE, la piste de basse se pose sur les mêmes accords, à son rythme. Un pas choisi, lui seul change. ⌘Z revient à l'idée d'avant.
- **Le groove** : chaque piste peut traîner derrière la grille, pousser devant, balancer un pas sur deux, ou varier un peu à chaque coup, en place et en force, comme quelqu'un. Huit grooves sont prêts : DROIT, MPC, IVRE, AU FOND, PRESSÉ, GARAGE, HUMAIN, FATIGUÉ. Dans l'écran GROOVE, deux pastilles par piste montrent où tombent les pas, et se tirent à la souris. Le groove reste quand on change de motif, de son ou d'ensemble ; arpèges, accords, répétitions et MIDI le suivent.
- **Le groove d'un WAV** : dans l'écran GROOVE, Tresse écoute une boucle de batterie, repère où tombent ses coups, et donne ce groove à tes huit pistes. Les kicks et les basses suivent le bas du spectre, les caisses le milieu, les charleys le haut. La boucle peut venir d'une piste ou d'un fichier.
- **CROISER** : le son de la piste glisse vers un autre, pris dans le catalogue ou sur une autre piste, et on s'arrête où l'on veut entre les deux. CONFIER À MACRO fait faire le chemin au gros bouton, qui peut ensuite le suivre tout seul dans le motif. GARDER range le croisement dans LES TIENS.
- **LE FONDU** : vers un autre oscillateur, CROISER fait jouer les deux sons ensemble et les mélange vraiment, un kick qui devient une cloche, une basse qui devient une voix. Chacun garde ses propres boutons ; le filtre, les effets et les LFO sont communs. MACRO fait aussi ce chemin, et avec REC, glisser l'étoile l'écrit dans le motif.
- **LA SCÈNE** : un écran pour jouer en direct. Les 16 motifs et les 8 pistes en grand ; ce qu'on touche part au début de la mesure suivante, tout ensemble. PRÉPARER compose la suite sans rien changer à ce qui joue, ENVOYER la lance. Huit scènes, de A à H, gardent un motif et ses coupures.
- **LA SCÈNE ENREGISTRÉE** : EN MORCEAU, puis joue. Tresse note tes changements de motifs et tes coupures, mesure par mesure, et en fait un MORCEAU que tu retouches ensuite comme un autre.
- **Des passages** entre les parties : chaque ticket dit comment la sienne finit. FILL, ROULEMENT de caisse, SANS KICK, FILTRE qui s'ouvre ou se ferme, ÉCHO qui déborde sur la suite, ROULE, BANDE qui s'arrête, un temps de SILENCE, ou SEC. La durée du morceau ne change pas, et BÂTIR LE MORCEAU en pose lui-même.
- **Un morceau par les variations** : sur l'écran VARIER, le + d'une carte la pose à la suite du morceau, dans son propre motif ; les parties s'affichent en bas. BÂTIR LE MORCEAU compose tout d'un coup, une cinquantaine de mesures, avec l'original et trois variations : les pistes entrent peu à peu, une pause au milieu, un retour plus fourni, une fin. Encore un clic en donne un autre ; un morceau déjà commencé n'est jamais effacé, le nouveau se met à la suite.
- **Le morceau** : des parties posées dans l'ordre, chacune avec son motif, son nombre de tours et ses pistes muettes. PLAY les joue à la suite, une fois ou en boucle. Cliquer une partie y va à la mesure suivante ; PRISE DU MORCEAU l'enregistre du début à la fin. Jusqu'à 64 parties, gardées dans le projet.
- **L'écran** : une tresse à huit brins. Chaque brin vibre avec le son de sa piste, chaque perle est un pas.
- **Les effets** : filtre et saturation par piste, écho calé sur le tempo, réverbération (celle de Rings), et la POMPE, où la piste 1 creuse les autres.
- **Deux LFO par piste**, calés sur le tempo, de seize mesures à la triple croche : sinus, triangle, deux rampes, carré, hasard par paliers, hasard lisse. Chacun fait bouger TIMBRE, MORPH, HARMONICS, la hauteur, le filtre, le niveau, le pan, BROYER ou BÉGAYER. La touche sous le mélange ouvre leur écran : on voit la courbe avancer, on la tire pour régler sa force, et sous VOIX elle traverse les voyelles. Le hasard est le même à chaque PLAY : une prise se refait à l'identique.
- **FILL**, à tenir : les pas au hasard jouent tous, et les percussions remplissent les trous, de plus en plus vers la fin de la mesure ; la grosse caisse ne bouge pas. Chaque pas peut aussi être réservé au FILL, ou s'y taire : clic droit sur le pas, puis TOUJOURS. Une piste qui a ses propres pas de FILL joue ceux-là, et rien d'autre.
- **Quatre effets à tenir** : ROULE prend les deux pas qui suivent et les répète en boucle, puis de plus en plus serré ; FILTRE coupe les aigus peu à peu ; ÉCHO y jette tout, sauf les grosses caisses ; BANDE ralentit jusqu'à l'arrêt. Lâchés, la musique reprend là où elle en serait. Ils s'entendent dans les prises, pistes séparées comprises.
- **Un arpégiateur par piste**, repris d'[Arpège](https://github.com/obareau/arpege) : 22 façons d'égrener un accord tenu, ou l'un de ses 304 motifs transposé par la touche jouée. Du 1/4 au 1/32, triolets compris, sur 1 à 4 octaves, avec MAINTIEN. Une seule touche peut faire tout l'accord, les pas du séquenceur s'égrènent aussi, même sur une seule note, et REC écrit l'arpège dans les pas.
- **Les prises** : en WAV 24 bits, calées sur la lecture. Elles partent sur un début de mesure et durent le nombre exact de mesures choisi, de 1 à 256, à l'échantillon près ; ou LIBRE, jusqu'au second clic. Le nombre de temps et le tempo sont écrits dans le fichier.
- **Les pistes séparées** : sur + PISTES, la prise garde aussi un fichier par piste, et un pour l'écho et la réverbération, dans un dossier à côté du mélange. Tous ont exactement la même longueur. Niveau, panoramique, filtre, distorsion et pompe y sont ; la CHAUFFE et le limiteur, qui travaillent sur l'ensemble, n'y sont pas. Ils sont en 32 bits flottants : une piste qui dépasse 0 dB n'est pas écrasée, il suffit de la baisser dans l'autre logiciel. Une piste restée muette n'a pas de fichier.
- **L'étagère** : une cassette par prise, à écouter (en boucle ou non), renommer, ou tirer vers le Finder ou un autre logiciel ; tirée par son coin PISTES, elle donne toutes ses pistes d'un coup. Les fichiers vont dans `~/Musique/Tresse`, ou dans le dossier de ton choix (DOSSIER DES PRISES).
- **La sortie son** : la carte de ton choix, dans le menu Sortie ou en bas à droite de la façade. Débranchée, elle reprend à son retour. Toujours en stéréo, sur les voies 1 et 2.
- **Le MIDI** : en entrée, canaux 1 à 8 vers les pistes, les autres vers la piste choisie. En sortie, chaque piste joue sur son canal, arpèges compris, vers l'appareil choisi et vers le port « Tresse », ouvert aux autres apps. NIVEAU à zéro : la piste ne joue que dehors.
- **Un contrôleur MIDI** : menu MIDI, puis RELIER UN CONTRÔLEUR. On clique un réglage, on tourne un bouton : c'est relié. Réglages de la piste choisie ou d'une piste précise, niveaux, muets, solos, tempo, motifs, lecture, REC, prise, FILL et effets à tenir. Un bouton attend de passer par la valeur affichée avant de la prendre, pour que rien ne saute en changeant de piste. En REC, HARMONICS, TIMBRE, MORPH et DECAY tournés au contrôleur s'écrivent dans les pas. Les liaisons restent d'un projet à l'autre.
- **L'horloge MIDI** : envoyée, avec départ et arrêt, ou suivie. Tresse prend alors le tempo, le départ, l'arrêt et la position de la machine qui mène.
- **Ableton Link** : tempo et début de mesure partagés avec les autres apps Link du réseau ; le départ et l'arrêt aussi, si l'on veut. Menu Horloge, ou en bas à droite de la façade.

![La façade](docs/facade.png)

![Les variations d'un motif](docs/variations.png)

![Les mouvements des boutons](docs/mouvements.png)

![Un WAV découpé en seize tranches](docs/wav.png)

![Un WAV calé sur le tempo](docs/cale.png)

![Un WAV en nuage de grains](docs/grain.png)

![Rattraper ce qu'on vient de jouer](docs/rattraper.png)

![Refondre des pistes en WAV](docs/refondre.png)

![Croiser deux sons](docs/croiser.png)

![Le fondu, d'un oscillateur à un autre](docs/fondu.png)

![La scène, pour jouer en direct](docs/scene.png)

![MACRO et les boutons qu'il tourne](docs/macro.png)

![Le groove, piste par piste](docs/groove.png)

![Les deux LFO d'une piste](docs/lfo.png)

![Le catalogue des motifs](docs/motifs.png)

![La gamme commune](docs/gamme.png)

![Les accords](docs/accords.png)

![Le morceau](docs/morceau.png)

![Relier un contrôleur](docs/liaisons.png)

![L'étagère des prises](docs/etagere.png)

![L'arpégiateur](docs/arpege.png)

## Les gestes

| Geste | Effet |
|---|---|
| Clic sur un pas | le pose ou l'ôte ; glisser de côté en pose plusieurs |
| Glisser un pas en hauteur | sa force |
| Clic droit sur un pas | le choisit : le clavier change sa note, les quatre grands réglages se verrouillent dessus |
| Option-clic sur un pas | la piste s'arrête là |
| Clic droit sur une piste ou un motif | garder, semer, décaler, copier, coller, vider |
| Majuscule-clic sur un motif | enchaîne jusqu'à lui |
| ⌘B, ⌘G | parcourir les sons, garder celui de la piste |
| ⇧⌘A | les mouvements des boutons |
| ⌘I, ⇧⌘I | poser un WAV sur la piste, le découper |
| ⇧⌘J, ⌘J | choisir ce que MACRO tourne, viser des boutons |
| ⇧⌘V | varier le motif en cours |
| ⌘Y, ⇧⌘Y | rattraper ce qu'on vient de jouer, choisir la phrase |
| ⇧⌘D | refondre des pistes en WAV |
| ⇧⌘T | le groove de chaque piste ; Option-clic sur une pastille : retour à zéro |
| ⇧⌘X | croiser le son de la piste avec un autre |
| ⇧⌘S | la scène ; 1 à 8 coupent ou remettent les pistes, ⇧1 à ⇧8 lancent les scènes |
| ⇧⌘L | régler les deux LFO de la piste |
| ⇧⌘B, ⇧⌘G | parcourir les motifs, garder celui en cours |
| ⌘↓, ⌘↑ | le suivant, le précédent, dans le catalogue ouvert |
| ⇧⌘K | la gamme commune ; Majuscule-clic sur GAMME : marche ou arrêt |
| ⇧⌘H | les accords de la piste ; Majuscule-clic sur ACCORD : marche ou arrêt |
| ⇧⌘P | proposer une suite d'accords pour la piste |
| ⇧⌘M | composer le morceau ; Majuscule-clic sur MORCEAU : le jouer, ou non |
| ⌘E, ⇧⌘E | arpégiateur : marche ou arrêt, réglages |
| ⌘R, ⇧⌘R | prise, étagère des prises |
| Espace, Retour | lecture, REC |
| 1 à 8, avec Majuscule | choisir une piste, la rendre muette |
| C, V, B, N et la touche suivante (, en AZERTY) | tenir FILL, ROULE, FILTRE, ÉCHO, BANDE ; avec Majuscule, la touche reste enfoncée |
| Rangée du milieu du clavier | le piano ; les deux premières touches du bas changent d'octave |

En REC pendant la lecture, tourner un bouton de piste écrit son mouvement dans le motif ; le bouton revient ensuite où il était.

## À savoir

- Un contrôleur se relie par ses CC à 7 bits. Les pads qui envoient des notes jouent les pistes. Tresse ne renvoie pas les valeurs vers les voyants du contrôleur. Un bouton sans fin doit envoyer 1 dans un sens et 127 dans l'autre.
- Avec Link, charger un ensemble ou un projet dans une session à plusieurs garde le tempo de la session.
- macOS demande l'accès au réseau local la première fois qu'on allume Link.
- La gamme accorde les notes jouées, pas l'intérieur des oscillateurs ACCORD, CORDES et PUCE : leur accord garde ses intervalles.
- Chaque piste joue une note à la fois, ou un accord bâti sur elle avec ACCORD.
- Un WAV est gardé en mono, et coupé à trois minutes. Sans CALÉ, l'accélérer le monte. Découpé, chaque tranche part sur son pas et reste calée de toute façon. TEMPO règle Tresse sur celui du fichier : celui qu'il indique, sinon une estimation entre 80 et 160 BPM, qui suppose une boucle bien coupée.
- L'étirement s'entend quand il est fort : les sons graves et les mélanges chargés prennent un léger grain, et les silences d'une batterie très ralentie se remplissent de sa queue. Calé, ENVERS bascule d'un coup au lieu de fondre.
- Un projet avec un WAV calé demande Tresse 0.22 ; avec un WAV en GRAIN, Tresse 0.23 ; avec un accord propre à un pas, Tresse 0.24 ; avec un égrené propre à un pas, Tresse 0.25 ; avec un groove, Tresse 0.27.
- Une piste qui pousse attend quand même la grille au tout premier pas, et là où le motif ou la partie change. La main humaine refait les mêmes écarts à chaque PLAY. REC écrit sur la grille, et le groove se pose dessus : jouée en direct puis relue, une note peut donc se décaler.
- Les accords se bâtissent dans la gamme du projet : pour une note étrangère, il faut changer de gamme.
- Au premier ÉCOUTER ou PRENDRE, macOS demande l'accès au micro : il couvre toutes les entrées, carte son comprise. Il peut le redemander après une mise à jour. L'entrée n'est ouverte que pendant que l'écran WAV l'est, et Tresse ne la renvoie pas dans ses haut-parleurs. La prise est en mono.
- Le vrai retard d'une carte dépasse parfois celui qu'elle annonce. Pour le régler : relie une sortie à l'entrée, prends un kick de Tresse, et corrige avec − et + jusqu'à ce que les deux tombent ensemble.
- RATTRAPER garde les 4000 dernières notes, jusqu'à ce qu'on quitte Tresse. Une piste joue une note à la fois : de plusieurs touches enfoncées ensemble, il garde la dernière. À l'arrêt, il comprend un tempo à 20 % près de celui de Tresse, et prend la première note pour le premier temps.
- REFONDRE rend un WAV en mono, sans la CHAUFFE ni le limiteur, de quatre mesures au plus. Les sons appartiennent au projet : si la piste qui reçoit joue dans d'autres motifs, son son y change aussi, et l'écran le dit. Les pas au hasard sont figés tels qu'ils sont tombés.
- Un fondu demande deux oscillateurs, donc environ deux fois plus de calcul pour sa piste. Arrivé au bout, il n'en garde qu'un, sauf si MACRO ou un mouvement s'en sert. Les boutons d'oscillateur règlent le son le plus proche de l'étoile ; MACRO et les mouvements poussent les deux. Un LFO qui change de but s'éteint au passage.
- LA SCÈNE ENREGISTRÉE note les motifs et les pistes qui jouent, à la mesure près : ni les boutons tournés, ni MACRO, ni les effets tenus. Elle remplace le morceau en place (⌘Z le rend) et s'arrête à 64 parties. Une partie prise au milieu d'un motif compte en mesures, « 3M », au lieu de tours.
- Un projet avec un fondu ou une partie en mesures ne s'ouvre pas dans les versions d'avant la 0.30.
- Le groove d'un WAV demande une boucle nette, qui commence sur un temps et finit juste. Un écart de moins de 6 ms compte pour zéro, et une boucle sans coups clairs est refusée. Les trois boucles livrées avec Tresse sont droites.
- LA SCÈNE coupe le son d'une piste, pas ses effets : l'écho et la réverb déjà partis finissent. Toucher un motif arrête le mode MORCEAU.
- Découpé, un WAV n'est pas accordé par la gamme. Entier ou en GRAIN, il l'est.
- Un projet qui contient un WAV ne s'ouvre pas dans Tresse 0.20 ou plus ancienne.
- BÉGAYER reprend un morceau à chaque temps : les notes jouées entre deux temps se taisent tant qu'il répète.
- Une macro gardée vise toujours les mêmes pistes, aux mêmes arrivées ; seules les douze prêtes s'adaptent au projet.
- MACRO tourne les vingt réglages de piste qui peuvent bouger, et quatre boutons généraux. TON, l'oscillateur et le tempo n'en font pas partie. REVIENT vaut pour la souris : un bouton de contrôleur reste où on le laisse.
- Un LFO qui vise la hauteur glisse librement : la gamme commune ne le rattrape pas. Un contrôleur MIDI règle le premier LFO, pas le second.
- Les sons appartiennent au projet, pas au motif : changer de motif garde les mêmes sons.

## Construire

macOS 12.3 ou plus, Command Line Tools (Xcode inutile).

```bash
bash build_app.sh --install
```

Vérifications, sans son :

```bash
T=build/Tresse.app/Contents/MacOS/Tresse
$T --selftest; $T --selftest-presets; $T --selftest-motifs; $T --selftest-arpege; $T --selftest-midi
TRESSE_SUPPORT=$(mktemp -d) $T --selftest-gestes
TRESSE_MUTE=1 $T --selftest-sorties
```

## Licences

Le code de Tresse est sous licence MIT ([LICENSE](LICENSE)). Il utilise Ableton Link, sous GPL v2 ou plus récente, rangé à part dans `Sources/CLink/upstream` avec asio (Boost) : l'app complète se distribue donc sous **GPL v2 ou plus récente**. Les WAV du dossier `Sons`, joués et enregistrés par Tresse, sont sous licence MIT. Les oscillateurs de Plaits, la réverbération de Rings et stmlib sont d'Emilie Gillet, sous licence MIT aussi, dans `Sources/CTresse/upstream`, sans modification. Sans lien avec Mutable Instruments ni Ableton.
