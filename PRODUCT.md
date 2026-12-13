# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users

**Utilisateur principal, celui pour qui on tranche en cas de conflit : le noyau opérationnel de Semisto**, environ huit personnes en Wallonie, qui passent leur journée de travail dans l'app. Ils pilotent les projets de jardins-forêts (particuliers, communes, entreprises), l'Academy (activités, inscriptions, paiements), l'Administratif (pièces, Stripe, CODA, Peppol, TVA), les membres et les Semos. Ils travaillent surtout au bureau, sur ordinateur ; le téléphone sert d'abord à consulter.

Audiences secondaires : la quarantaine de membres de l'association (espace membre sur `my.semisto.org`), les coordinateurs des autres hubs européens, et des personnes sans compte qui passent par les surfaces publiques tokenisées (inscriptions, paiement, avis de séance, sondages, formateurs invités), listées dans `docs/surfaces-publiques.md`.

## Product Purpose

My Semisto est l'application de Semisto, association dont la mission est de transformer l'Europe en forêts comestibles. Elle réunit le travail de l'association dans un seul outil : projets et réunions, Academy, Administratif, espace membre, Semos, Marketplace et missions bénévoles. La v2 garde le backend Rails de la v1 et remplace l'interface Hotwire par une application React, écran par écran ; chaque ligne de l'inventaire v1 devient un test de parité.

Le succès : le noyau fait tout son travail quotidien dans My Semisto sans outil à côté, et un nouveau hub peut démarrer avec le même outil.

## Positioning

**Le modèle Semisto, clonable par hub.** Chaque groupe local de Semisto en Europe reçoit son espace (`Hub` = tenant, isolation stricte) avec l'outil complet de l'association, prêt à l'emploi. La réplication du modèle Semisto passe par l'app : prouver localement en Wallonie, puis rendre le mode opératoire reproductible ailleurs. Un SaaS de gestion de projet ou de compta générique ne porte ni ce modèle métier ni cette logique de réplication.

La lignée « Basecamp 5 pour Semisto » (`docs/design-direction-basecamp.md`) ne fait plus foi pour la v2 : elle reste un document historique, pas une position produit.

## Operating Context

- Travail de bureau, sur ordinateur, en journée ; consultation sur téléphone (PWA).
- L'équipe est francophone ; les e-mails et les pages publiques ouvertes depuis un e-mail restent rendus par Rails.
- Outils et flux qui entrent dans l'app : relevés bancaires CODA, Stripe, factures Peppol, déclarations TVA belges, agenda (flux iCal), e-mails entrants (Action Mailbox).
- Une API `/api/v1` (OpenAPI) et des agents IA agissent au nom des personnes connectées, jamais avec plus de droits que l'écran.

## Capabilities and Constraints

- Multi-hubs, isolation stricte : aucune fuite entre hubs. `User` global, scoping par hub courant.
- Tout contenu est un `Recording` : commentaires, mentions, abonnements, activité, corbeille, recherche et API écrits une fois.
- L'API ne donne jamais plus que l'écran au même utilisateur.
- Les surfaces publiques forment une liste close (`docs/surfaces-publiques.md`), vérifiée par les tests.
- i18n : tout externalisé, français livré.
- Dépôt public sous licence AGPL-3.0 : aucune donnée réelle (personnes, montants nominatifs, exports, secrets, adresses d'infrastructure). Les tests et le décor utilisent des personnes fictives (`@exemple.org`).
- Livraison par PR courtes, une fonction utilisable chacune ; parité v1 vérifiée.
- **Décision ouverte** : la position produit qui remplace la lignée Basecamp comme règle de décision détaillée écran par écran n'est pas encore écrite au-delà de la réplication par hub.

## Brand Commitments

- Nom du produit : **My Semisto**. « Terranova » est l'ancien nom, encore présent dans des documents et des noms techniques.
- Design system existant « Humus & Prune » : `docs/design-tokens.json`, `docs/design-preview.html`.
- Libellés en français, jamais l'anglais Basecamp recopié tel quel.
- Jamais de tiret cadratin.
- On écrit « forêt comestible », jamais « forêt » seul.

## Evidence on Hand

- Décor de démonstration fictif : `docs/demo-projects.md`.
- Inventaire v1 et canevas des maquettes v2 : sources de vérité de la parité.
- Aucun témoignage, chiffre d'usage ou étude de cas dans le dépôt, et aucun ne doit y entrer : les données réelles restent hors du dépôt.

## Product Principles

1. **Le noyau d'abord.** Quand un besoin du noyau opérationnel entre en conflit avec celui d'une audience secondaire, le noyau l'emporte.
2. **Clonable par construction.** Toute fonction doit marcher pour n'importe quel hub sans adaptation propre à la Wallonie ; ce qui est spécifique se règle par hub, pas dans le code.
3. **Un seul outil pour le métier.** Le travail quotidien de l'association ne doit pas exiger d'outil à côté.
4. **Jamais plus que l'écran.** Les droits sont les mêmes pour une personne, son API et ses agents.
5. **Parité avant nouveauté.** La v2 remplace la v1 écran par écran sans rien perdre de ce que la v1 permettait.

## Accessibility & Inclusion

Cible : **WCAG 2.1 AA**, sur ordinateur comme sur mobile (PWA).
