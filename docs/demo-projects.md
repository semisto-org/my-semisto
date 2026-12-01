# Projets de démonstration — mode d'emploi

> Pour la présentation de Terranova. Deux projets crédibles, montés dans le hub réel, retirables d'un geste. Issue #893.

## Ce que c'est

Deux projets fictifs, montés par une commande, dans le hub réel — donc visibles sur l'application réelle, avec les vrais écrans, les vraies couleurs de pôle et les vrais gestes. C'est le seul moyen de démontrer Terranova sans faire une maquette à côté.

| Projet | Pôle | Ce qu'il montre |
|---|---|---|
| **DÉMO — Cursus Concepteur·rice de forêts comestibles** | Academy | Un cursus en cours de route : trois annonces, deux listes de préparation, cinq sessions au calendrier, quatre documents pédagogiques, neuf inscrits (confirmés, en attente, désistés), des heures pointées, un salon actif. |
| **DÉMO — Jardin-forêt des Griants** | Design Lab | Un design de bout en bout : compte rendu de relevé, plan de masse à valider, devis envoyé, palette végétale de onze espèces sur sept strates, chantier de plantation calé, cinq sessions, des heures. |

Chaque projet traverse **six outils** — le tableau de messages, les tâches, le calendrier, Docs & Fichiers, le salon, plus la liste des participants (formation) ou la palette végétale (design). Aucun écran vide : c'est le point sur lequel une démo tombe le plus souvent.

Toutes les dates sont **relatives au jour de la génération**. Une démo montée aujourd'hui montre encore du passé, du présent et de l'à-venir dans trois semaines.

## Les trois commandes

```bash
# Voir ce qu'il y a, sans rien toucher
bin/rails demo:status

# Monter les deux projets — relançable sans créer de doublons
bin/rails demo:seed

# Les retirer, eux et tout ce qu'ils ont produit
CONFIRM=<slug-du-hub> bin/rails demo:clear
```

En **production**, depuis le conteneur :

```bash
RAILS_ENV=production bin/rails demo:seed
RAILS_ENV=production CONFIRM=<slug-du-hub> bin/rails demo:clear
```

Variantes utiles :

| Variable | Effet |
|---|---|
| `HUB_SLUG=semisto-wallonie` | Choisit le hub. **Obligatoire** s'il y en a plusieurs en base. |
| `USER_EMAIL=m.brasseur@exemple.org` | Choisit le porteur (auteur des contenus, seul assigné des tâches). Par défaut, le premier membre humain du hub. |
| `DRY_RUN=1` | Sur `demo:clear` : dit ce qui partirait, ne détruit rien. |
| `CONFIRM=<slug>` | **Exigé** par `demo:clear` hors `DRY_RUN` : le retrait DÉTRUIT, il ne met pas à la corbeille. Recopier le slug du hub prouve qu'on sait sur quoi on tire. |

## Avant la présentation — la liste à cocher

1. `bin/rails demo:seed`, puis lire la sortie : **deux projets, six outils chacun**.
2. Ouvrir l'accueil : les deux cartes portent un badge jaune **« Démo »**.
3. Ouvrir chaque projet et cliquer les six outils — vérifier qu'aucun n'est vide.
4. Vérifier le calendrier global : les sessions des deux projets y apparaissent.

## Après la présentation

```bash
DRY_RUN=1 bin/rails demo:clear   # lire ce qui va partir
CONFIRM=<slug-du-hub> bin/rails demo:clear   # le faire
bin/rails demo:status            # doit dire « aucun projet de démonstration »
```

Le retrait emporte les projets, **tout ce qui en descend** (messages, tâches, documents, sessions, participants, heures, commentaires, abonnements, notifications, activité, corbeille comprise) et les **contacts de démonstration** posés dans le CRM. Il ne touche ni aux pôles, ni aux comptes, ni aux droits.

## Les garanties, et d'où elles viennent

**On les reconnaît.** Le nom commence par `DÉMO —`, un badge jaune s'affiche sur la carte et sur la page du projet, et la colonne `projects.demo` répond en base. Les trois sont nécessaires : un nom se renomme, un badge ne se requête pas, une colonne ne se voit pas.

**Elles ne comptent pas.** Les heures de démonstration sont écartées du total du hub et du rapport Timesheets ; l'activité de démonstration est écartée du reporting Academy (remplissage, présences, recette attendue). Elle reste en revanche **visible dans le catalogue des activités** — c'est là qu'on la présente. La ligne de partage est celle-ci : une démo doit se **voir**, elle ne doit pas se **compter**.

**Le CA ne peut pas bouger.** Ce n'est pas un filtre, c'est une absence : la génération ne crée aucune recette, aucune dépense, aucun paiement, aucun devis accepté. Les heures pointées sont marquées **bénévoles** et sans taux — même sorties de leur filtre, elles ne valoriseraient rien.

**Aucun e-mail ne part.** La génération ne pose jamais `Current.user`, et toute la notification de l'app est déjà gardée sur sa présence — la garde existait pour les imports de masse, elle sert ici. Le service **refuse de tourner** si `Current.user` est posé. En plus, les adresses des contacts de démonstration sont en `@demo.invalid`, un TLD réservé qui ne résout nulle part.

**Aucun compte réel n'est modifié.** La démo ne crée ni ne touche aucun utilisateur : les inscrits sont des **contacts** (CRM), et la seule personne assignée à des tâches est le porteur de la démo lui-même.

**Le retrait est refusé** si un projet de démonstration porte de la comptabilité réelle — quelqu'un se serait alors trompé de projet, et détruire effacerait une dépense vraie.

## Où c'est écrit

| Fichier | Rôle |
|---|---|
| `app/services/demo/seeder.rb` | Le contenu des deux projets |
| `app/services/demo/teardown.rb` | Le retrait |
| `lib/tasks/demo.rake` | Les trois portes |
| `test/services/demo_seed_test.rb` | Le round-trip, les agrégats, le silence |
| `test/integration/demo_badge_test.rb` | Le badge à l'écran |
