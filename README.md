# Dial Scroll — plugin Stream Deck +

Cadran configurable pour Stream Deck + : la rotation envoie une touche par tick avec **courbe d'accélération paramétrable**, l'**appui** et le **tap** envoient leur propre touche, le tout avec modificateurs **Ctrl/Alt/Shift** et **filtre par application** au premier plan.

Conçu à l'origine pour faire défiler les images d'une étude radiologique image par image, plus précis qu'une molette de souris classique.

100% PowerShell + .NET via P/Invoke `SendInput` — **aucun outil de dev requis** ni côté utilisateur ni côté machine de build. Tout est lisible dans `plugin.ps1`.

## Plateformes supportées

| OS | État | Notes |
|---|---|---|
| Windows 10 / 11 | ✅ Supporté | Plateforme de référence, c'est ce qui est livré ici. |
| macOS | ❌ Non supporté | Faisable mais demanderait une réécriture en Swift : les API utilisées (`SendInput`, `GetForegroundWindow` de `user32.dll`) sont spécifiques à Windows. Sur Mac il faudrait `CGEventPost` + `NSWorkspace`, plus la gestion des permissions Accessibilité. |
| Linux | ❌ Hors de portée | L'application Stream Deck d'Elgato n'existe pas sur Linux : le format `.streamDeckPlugin` n'y est pas chargeable. La communauté Linux utilise [`streamdeck-ui`](https://github.com/streamdeck-linux-gui/streamdeck-linux-gui) (Python), avec son propre système de plugins — ce serait un autre projet, pas un port. |

## Installation

1. Quitter l'application Stream Deck.
2. Double-cliquer sur `com.cuffe.dialscroll.streamDeckPlugin`.
3. L'app Stream Deck propose l'installation (avertissement « auteur non vérifié » : c'est normal pour un plugin hors Marketplace, accepter).
4. Glisser l'action **Scroll par tick** sur un cadran du Stream Deck +.

## Réglages (Property Inspector)

| Section | Réglage | Effet |
|---|---|---|
| Général | Titre sur l'écran | Texte affiché sur l'écran du cadran |
| Général | Filtre application | Si non vide, les touches ne sont envoyées que si le titre de la fenêtre au premier plan contient ce texte |
| Rotation | Sens horaire / antihoraire | Touche envoyée par tick dans chaque sens |
| Rotation | Modificateurs Ctrl / Alt / Shift | Combinaisons (ex. Ctrl+→) |
| Rotation | Courbe d'accélération | Exposant d'une fonction puissance (voir ci-dessous) |
| Rotation | Délai entre appuis | Pause en ms entre deux appuis successifs |
| Rotation | Plafond par à-coup | Limite dure d'appuis par événement |
| Appui | Touche + modificateurs | Action envoyée à l'appui sur le cadran |
| Tap | Touche + modificateurs | Action envoyée au tap sur la zone tactile |

Les réglages sont **par cadran** : deux cadrans peuvent porter la même action avec des configs différentes.

## Courbe d'accélération

Le firmware du Stream Deck + agrège les ticks rapides en un seul événement avec un compteur `ticks > 1`. Le plugin applique ensuite une courbe puissance :

```
appuis = round(ticks ^ courbe)
```

Avec la courbe **Moyenne (1.30)** :

| ticks reçus | appuis envoyés |
|---:|---:|
| 1 | 1 |
| 3 | 4 |
| 5 | 8 |
| 10 | 20 |
| 15 | 30 |

À 1 ou 2 ticks (rotation lente), toutes les courbes donnent quasi-identité : la précision est préservée. L'amplification ne joue que sur les rafales (rotation rapide).

## Diagnostic

Un log est écrit à chaque événement reçu :

```
%APPDATA%\Elgato\StreamDeck\Plugins\com.cuffe.dialscroll.sdPlugin\plugin.log
```

Passer `$script:Debug = $true` en haut de `plugin.ps1` pour logger aussi les événements ignorés (filtre app, dialDown sans touche assignée, etc.).

## Auteur

Grégory Cuffel — code personnel, aucun support garanti. Fais-en ce que tu veux.
