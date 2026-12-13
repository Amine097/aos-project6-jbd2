# Présentation finale : thème et organisation

10 min de présentation + 5 min de questions, 3 orateurs, slides en anglais. Slides à rendre le 14 décembre,
passage le 15 ou le 16.

## 1. Le message

> **Le journal réimprime toute la page pour corriger un mot.**
> Un fsync : 24 KiB écrits dans le journal, 69 octets qui ont vraiment changé.

Si le public ne retient qu'une phrase, c'est celle-là. Le reste répond à trois questions :
comment on le sait (Amine), pourquoi on peut y croire (Haythem), et quand ça coûte cher (Nils).

La découverte à garder pour la fin : **ce qui change ne dépend presque pas de la fréquence des fsync**
(111 à 138 octets par fichier créé, soit environ 3 % des données de l'utilisateur). **Ce que le journal
écrit, si** : de 49 KB à 4,6 KB par fichier.

## 2. Le thème visuel : la correction d'épreuves

Un journal, une page, un mot corrigé au stylo rouge. L'image colle au sujet : jbd2 est un *journal* qui
écrit par *pages* de 4 KiB, et on mesure les *corrections*.

- **Motif récurrent : la page de 4 KiB**, dessinée comme une grille. Sur le titre, un carré = un octet :
  4096 carrés bleu pâle, 15 rouges. La page revient pour le commit (6 pages), les cas limites et la fin.
- **Deux encres, avec le même sens partout** (schémas et graphes) :
  - bleu `#2f62a8` = ce que le journal **écrit** ;
  - rouge `#d8371f` = ce qui a **changé**.
  Ce couple passe le contrôle de lisibilité pour les daltoniens. Le vert sert seulement à « test réussi ».
- **Fond** blanc légèrement gris `#f7f8f9`, texte `#16202e`.
- **Typo :** Georgia pour les titres (la page imprimée), Segoe UI pour les étiquettes, Consolas pour le code.
- **Règles :** une idée par slide, le titre dit la conclusion, pas de petit texte (seuls le pied de page et les axes descendent à 15 et 16 px, sur 1280×720).

## 3. L'histoire, slide par slide

| # | Orateur | Slide | Idée unique | Temps | Critère de notation |
|---|---|---|---|---:|---|
| 1 | Amine | The journal reprints the whole page to fix one word | 4096 octets, 15 changés | 25 s | motivation |
| 2 | Amine | One fsync writes 24 KiB to the journal. 69 B changed. | un commit à l'échelle | 35 s | motivation (25 %) |
| 3 | Amine | Two moments to look at a block | pré-image et post-image, copie gelée | 70 s | investigation (25 %) |
| 4 | Amine | When one of the two images is missing | bloc neuf, bloc libéré | 30 s | implémentation (30 %) |
| 5 | Amine | From a block to a number you can read | collecter, agréger, exposer | 30 s | architecture (25 %) |
| | | **Passage à Haythem** | | **3:10** | |
| 6 | Haythem | We read, jbd2 writes | pourquoi rien ne change | 40 s | investigation : pas de perturbation |
| 7 | Haythem | 401 file system tests, no new failure | 401 tests exécutés, 4 échecs aussi sur vanilla | 50 s | correction |
| 8 | Haythem | Every commit logs at least 4.9× what it needs | distribution par commit | 55 s | statistiques du noyau (25 %) |
| 9 | Haythem | What does watching cost? | capture activée / désactivée | 45 s | analyse : perturbation (20 %) |
| | | **Passage à Nils** | | **3:10** | |
| 10 | Nils | Three workloads, three fsync habits | ce qu'on a lancé | 25 s | analyse |
| 11 | Nils | The change stays the same, the journal does not | par fichier, 3 fréquences | 55 s | motivation + analyse |
| 12 | Nils | The more you fsync, the more you waste | rapport écrit / changé, tous les workloads | 40 s | analyse (3 benchmarks) |
| 13 | Nils | Mostly bytes that did not change | sources du surcoût | 40 s | analyse : sources |
| 14 | Nils | Same news, far less paper | conclusion | 30 s | |
| | | **Fin** | | **3:10** | |

**Total : 9 min 30, marge 30 s.** Deux passages de parole seulement.

Les phrases de passage (elles font avancer l'histoire, pas de « now X will talk about ») :
- Amine → Haythem : *"So we have a number. Haythem, can we trust it?"*
- Haythem → Nils : *"So the number is safe to use. Nils, when does it hurt?"*

Si on est en retard : Amine raccourcit la 5, Haythem la 9, Nils la 10. On ne coupe jamais 2, 3, 8 et 11.

### Slides de secours (questions)

| # | Slide | Qui répond |
|---|---|---|
| B1 | Les points de capture dans le code, avec les verrous | Amine |
| B2 | Et si on paie un en-tête par morceau modifié ? | Amine |
| B3 | Le poids des checksums ext4 | Amine |
| B4 | Les 4 échecs xfstests, et CrashMonkey | Haythem |
| B5 | Limites connues | Amine |

## 4. Les données

**Tous les graphes et les grands chiffres des slides lisent `data.js`.** Chaque entrée porte son fichier
source. Une valeur `null` affiche « DATA PENDING » ; dès qu'on met les chiffres, le graphe apparaît.

Pour ajouter un résultat (depuis ce dossier) :

```sh
./summarise.py totals  ../../results/varmail1_rep?.txt     # moyenne des compteurs /proc sur les runs
./summarise.py commits ../../results/commits_xxx.log       # distribution par commit
```

On colle la ligne affichée dans l'entrée correspondante de `data.js`, puis `./build.sh` refait les PDF.

| Donnée attendue | De qui | Où dans `data.js` | Slides |
|---|---|---|---|
| varmail 1 et 10 threads, **10000 fichiers**, 5 runs | Nils | `workloads`, `varmail1` et `varmail10` | 12, 13 |
| compilation du noyau | Nils | `workloads`, `kernel` | 12, 13 |
| capture activée / désactivée, même machine, 5 runs ou plus | Haythem | `perturbation` | 9 |
| xfstests complet sur vanilla | nous ou Haythem | `xfstests.vanilla_full` | 7 |

À relire à la main quand les données arrivent, car un titre est une conclusion : le titre de la 12, la phrase
de la 14, et les passages **[À COMPLÉTER]** de `notes.html`.

## 5. Les fichiers

- `slides.html` : le deck. Touche `P` pour présenter, flèches pour avancer, `Échap` pour sortir.
- `slides.pdf` : la version à rendre.
- `notes.html`, `notes.pdf` : notes par orateur et questions probables.
- `data.js` : les chiffres. `deck.js` : les dessins et graphes. `deck.css` : le style.
- `summarise.py` : fichiers de résultats → entrées de `data.js`. `build.sh` : refait les deux PDF.
