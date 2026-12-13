# My Semisto

L'application de [Semisto](https://www.semisto.org), association qui plante des forêts comestibles et des jardins multi-étagés en Europe : projets et réunions, Academy (activités, inscriptions, paiements), Pépinière et catalogue botanique Planto, Administratif (pièces, Stripe, CODA, Peppol, TVA), espace membre, Semos, Marketplace et missions bénévoles. Multi-hubs : chaque groupe local de Semisto en Europe a son espace.

Version 2 en construction : le backend Rails de la v1 est gardé tel quel, l'interface passe de Hotwire à React, écran par écran.

## Démarrer

```
bundle install
bin/rails db:prepare
bin/dev
```

Tests : `bin/rails test` (et `bin/system-tests` pour le banc navigateur). Avant de pousser : `bin/garde-donnees`.

## Données

Ce dépôt ne contient aucune donnée réelle. Les tests et le décor de démonstration utilisent des personnes fictives. Les adresses, identifiants et clés de l'infrastructure se configurent par variables d'environnement.

## Licence

[GNU Affero General Public License v3.0](LICENSE). Tu peux réutiliser, modifier et héberger ce code ; si tu en héberges une version modifiée, publie tes modifications sous la même licence.
