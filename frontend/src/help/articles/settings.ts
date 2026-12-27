// The account, the hub's settings and the network of hubs.
import { BREADCRUMB, MAIN_FORM, PAGE_TITLE, section, step, type HelpArticle } from "../types";

const account = (rest: string) => new RegExp(String.raw`^\/account${rest}$`);
const hub = (rest: string) => new RegExp(String.raw`^\/hub\/(settings|reglages)${rest}$`);
const network = (rest: string) => new RegExp(String.raw`^\/network\/${rest}$`);

const ACCOUNT_NAV = step(['main nav[aria-label="Sections du compte"]'], "Les sections", "Profil, mot de passe, préférences, notifications et jetons.");
const SETTINGS_NAV = step(['main nav[aria-label="Sections des réglages"]', 'main aside[aria-label="Réglages du hub"]'], "Tous les réglages", "Le hub, les personnes, les Semos, les carnets, les connexions et les données.");

/** A settings screen whose tour points at its content, then at the settings menu. */
function setting(id: string, title: string, paths: string[], intro: string, sections: HelpArticle["sections"], first: [string | string[], string, string]): HelpArticle {
  return { id, title, matches: paths.map(hub), intro, sections, tour: [step(...first), SETTINGS_NAV] };
}

export const SETTINGS_ARTICLES: HelpArticle[] = [
  {
    id: "account",
    title: "Ton compte",
    matches: [account("")],
    intro: "Ta photo, ton nom, ton fuseau horaire et tes adresses e-mail.",
    sections: [section("Tes adresses", "Tu peux te connecter avec chacune d'elles.", "La principale reçoit tes e-mails. Une nouvelle adresse se confirme par un lien.")],
    tour: [ACCOUNT_NAV, step(['[data-testid="compte-avatar"]'], "Ta photo", "Elle apparaît partout où tu écris."), step(['[data-testid="compte-profil"]'], "Ton profil", "Ton nom et ton fuseau horaire."), step(['[data-testid="compte-adresses"]'], "Tes adresses e-mail", "Ajoute celle que tu utilises aussi.")],
  },
  {
    id: "account-password",
    title: "Ton mot de passe",
    matches: [account("\\/password")],
    intro: "Change ton mot de passe. Il te faut l'actuel.",
    sections: [section("Un bon mot de passe", "Long, et utilisé nulle part ailleurs. Un gestionnaire de mots de passe t'aide à le retenir.")],
    tour: [step(['[data-testid="compte-mot-de-passe"]'], "Le changer", "L'actuel, puis le nouveau deux fois."), ACCOUNT_NAV],
  },
  {
    id: "account-preferences",
    title: "Tes préférences",
    matches: [account("\\/preferences")],
    intro: "La langue, le format de l'heure et tes absences.",
    sections: [section("T'absenter", "Ton avatar porte la mention, et la personne qui t'assigne une tâche est prévenue.", "Rien n'est bloqué, et tes notifications ne changent pas.")],
    tour: [step(['[data-testid="compte-langue"]'], "La langue", "Celle de tes e-mails et des pages qu'ils ouvrent."), step(['[data-testid="compte-format-heure"]'], "L'heure", "24 heures ou 12 heures."), step(['[data-testid="compte-absence"]'], "Une absence", "Des dates et, si tu veux, un mot.")],
  },
  {
    id: "account-notifications",
    title: "Tes notifications",
    matches: [account("\\/notifications")],
    intro: "Choisis ce qui te prévient, par quel canal, et quand le travail peut attendre.",
    sections: [
      section("Trouver le bon réglage", "Trop de bruit ? Réduis d'abord la portée, puis décoche ce qui ne te sert pas.", "Le silence met les alertes en pause : tout t'attend quand tu le lèves.", "Chaque appareil s'active à part."),
    ],
    tour: [step(['[data-testid="compte-silence"]'], "Le silence", "Une pause, sans rien perdre."), step(['[data-testid="compte-appareil"]'], "Sur cet appareil", "Pour être prévenu·e même quand My Semisto est fermé."), step(['[data-testid="compte-quoi"]'], "Ce qui te notifie", "Garde ce qui t'aide, décoche le reste."), step(['[data-testid="compte-quand"]'], "Quand", "Tes heures de travail, si tu veux.")],
  },
  {
    id: "account-tokens",
    title: "Tes jetons API",
    matches: [account("\\/api_tokens")],
    intro: "Un jeton laisse un assistant ou un script agir dans My Semisto, avec exactement tes droits.",
    sections: [section("Connecter Claude", "Copie l'adresse du connecteur, ajoute-la dans Claude, puis donne ton accord."), section("Prudence", "Un jeton s'affiche une seule fois. Garde-le comme un mot de passe.", "Tu ne l'utilises plus ? Révoque-le.")],
    tour: [step(['main section[aria-labelledby="compte-section"]'], "Connecteur et jetons", "L'adresse à copier, et tes jetons en cours."), ACCOUNT_NAV],
  },
  {
    id: "settings",
    title: "Les réglages du hub",
    matches: [hub("")],
    intro: "Tout ce qui se règle pour le hub entier. Un changement ici touche toute l'équipe.",
    sections: [section("S'y retrouver", "Le hub : langue, finances, pôles, outils, modèles.", "Les personnes : rôles, groupes, écran d'accueil.", "Les connexions : Google Agenda, Nova, jetons.", "Les données : exports, corbeille, e-mails envoyés.")],
    tour: [step(['[data-testid="settings-home-hub"]'], "Le hub", "Ses règles et ses modèles."), step(['[data-testid="settings-home-personnes"]'], "Les personnes", "Qui est là, avec quels droits."), step(['[data-testid="settings-home-connexions"]'], "Les connexions", "Google Agenda, Nova et l'API."), step(['[data-testid="settings-home-data"]'], "Les données", "Exporter, restaurer, vérifier un envoi.")],
  },
  setting("settings-people", "Les personnes et leurs rôles", ["\\/personnes"], "Qui fait partie du hub, et ce que chacun·e peut voir ou faire.", [section("Rôle et accès", "Un admin règle le hub, un membre y travaille.", "Les accès ouvrent un espace précis : Finances, Administratif, Contacts, Academy, Design Labs Dashboard.", "Donne seulement ce qui sert : on ajoute plus facilement qu'on ne retire.")], [["main ul", PAGE_TITLE[1]!], "Les personnes", "Le rôle, les accès, et le menu ··· pour le reste."]),
  setting("settings-groups", "Les groupes", ["\\/groupes"], "Un groupe rassemble des personnes pour les mentionner et les inviter ensemble.", [section("Un bon groupe", "Il correspond à une vraie équipe : « Équipe Academy », « Pépinière ».", "Il sert aussi à ouvrir un dossier de la Bibliothèque à plusieurs personnes.")], ['main section[aria-labelledby="groupe-creer"]', "Nouveau groupe", "Un nom, puis les personnes."]),
  setting("settings-welcome", "L'écran d'accueil", ["\\/welcome-screen"], "Un écran public pour faire entrer l'équipe : chacun clique sur son nom et pose son mot de passe.", [section("À utiliser le temps d'un lancement", "Allume-le quand l'équipe arrive, éteins-le ensuite. Éteint, son adresse ne répond pas.")], [PAGE_TITLE, "Allumé ou éteint", "Vérifie son état avant de partager l'adresse."]),
  setting("settings-reassign", "Réassigner le travail de quelqu'un", ["\\/reassign"], "Transférer les tâches et les cartes d'une personne, les libérer, ou ajouter quelqu'un dessus.", [section("Quand l'utiliser", "Quand quelqu'un part, arrive ou s'absente longtemps.", "Tu peux te limiter à un seul projet.")], [["main form", PAGE_TITLE[1]!], "D'abord, de qui", "Tu verras ce qui est concerné avant de confirmer."]),
  setting("settings-language", "La langue du hub", ["\\/language"], "La langue des personnes qui n'ont pas choisi la leur, et celle des nouveaux comptes.", [section("Chacun reste libre", "Chaque personne choisit sa langue dans son compte.")], [["main form", "main select"], "La langue par défaut", "Elle ne change rien pour qui a déjà choisi."]),
  setting("settings-finances", "Les réglages de Finances", ["\\/finances"], "Deux repères pour lire les chiffres. Ils ne modifient aucune pièce.", [section("Les deux repères", "Le seuil de sécurité : en dessous, la trésorerie est « tendue ».", "Le taux horaire du Design Lab : vide, les heures ne sont pas valorisées.")], [MAIN_FORM, "Les repères", "À fixer en équipe, pas tout seul."]),
  setting("settings-taxes", "La fiscalité", ["\\/taxes"], "Les taux de TVA proposés dans le hub, et le tarif du kilomètre.", [section("Avant de changer", "Les pièces déjà encodées gardent leur taux.")], [["main form", PAGE_TITLE[1]!], "Taux et tarif", "Sépare les taux par des virgules."]),
  setting("settings-accounting-categories", "Les catégories comptables du hub", ["\\/categories-financieres"], "La liste des catégories proposées pour les dépenses et les recettes.", [section("Bon à savoir", "Renommer une catégorie la renomme sur toutes ses pièces.")], [["main form", PAGE_TITLE[1]!], "La liste", "Des noms courts, compris de tout le monde."]),
  setting("settings-poles", "Les pôles", ["\\/poles"], "Les pôles de Semisto, et la part du bénéfice que chacun verse au pot commun.", [section("La contribution", "Elle s'applique aux activités dont la première séance tombe après sa date.", "Pour changer de taux, pose une nouvelle règle à une nouvelle date.")], [["main form", PAGE_TITLE[1]!], "Pôle par pôle", "Son nom, son état et sa contribution."]),
  setting("settings-tools", "Les outils des projets", ["\\/outils"], "Les outils que les projets peuvent utiliser, et le nom qu'ils portent.", [section("Désactiver un outil", "Il disparaît tout de suite de tous les projets, sans rien supprimer : le réactiver le ramène avec son contenu.", "Un nouveau nom vaut pour les prochains projets.")], [["main ul", PAGE_TITLE[1]!], "Les outils", "Regarde combien de projets s'en servent avant de couper."]),
  setting("settings-message-categories", "Les catégories de messages", ["\\/categories-messages"], "Les catégories proposées dans les prochains projets, avec leur emoji.", [section("Portée", "Les projets existants gardent les leurs, et chaque projet peut en ajouter.")], [MAIN_FORM, "Emoji et nom", "Cinq ou six suffisent."]),
  setting("settings-meeting-types", "Les types de réunion", ["\\/types-reunion"], "Les réunions récurrentes du hub, avec leurs liens utiles et leur préparation.", [section("Ce que ça apporte", "Une semaine avant, chacun est invité à proposer ses points.", "Cinq jours avant, les organisateurs voient où en est l'ordre du jour.")], [MAIN_FORM, "Un type de réunion", "Un nom, et comment on la prépare."]),
  setting("settings-projects", "Les projets du hub", ["\\/projets"], "Qui a accès à quoi, et les réglages de chaque projet, sur un seul écran.", [section("Ouvert ou sur invitation", "Ouvert : tout le hub y a accès. Sur invitation : seulement les personnes choisies.", "Un clic sur un réglage l'active ou le coupe.")], ['main section[aria-labelledby="projets-ouverts"]', "Ouverts à tout le hub", "Puis viennent les projets sur invitation."]),
  setting("settings-template", "Un modèle de projet", ["\\/modeles\\/\\d+"], "Ce que recevra chaque projet créé à partir de ce modèle : ses outils, ses listes, ses documents.", [section("Portée", "Un changement vaut pour les prochains projets. Ceux qui existent ne bougent pas.")], [PAGE_TITLE, "Le modèle", "Prépare-le comme un vrai projet."]),
  setting("settings-templates", "Les modèles de projet", ["\\/modeles"], "Des projets types à relancer d'un clic, avec leurs outils et leurs listes.", [section("Deux façons d'en créer", "D'ici, à partir de rien.", "Depuis un projet réussi : menu ···, « Enregistrer comme modèle ».")], [MAIN_FORM, "Nouveau modèle", "Un nom qui dit à quoi il sert."]),
  setting("settings-list-templates", "Les modèles de liste", ["\\/modeles-listes"], "Des listes de tâches types, à déposer dans n'importe quel projet.", [section("Pourquoi", "Chaque plantation de forêt comestible refait les mêmes étapes : on les écrit une fois.")], [["main form", PAGE_TITLE[1]!], "Les modèles", "Écris-les après un projet, pendant que c'est frais."]),
  setting("settings-semos", "Les débouchés Semos", ["\\/semos-outlets"], "Ce que Semisto propose contre des Semos : le catalogue, les prix, les stocks et les bons à remettre.", [section("Remettre un bon", "La personne présente son code : marque le bon remis une fois la chose donnée.", "Annuler un bon non remis rend les Semos et le stock."), section("Le catalogue", "Un débouché déjà vendu ne se supprime pas : retire-le de la vente.")], [PAGE_TITLE, "Bons et catalogue", "Les bons à remettre viennent en premier."]),
  setting("settings-marketplace", "La marketplace des membres", ["\\/marketplace"], "Qui relit les annonces, et combien d'entre elles donnent une récompense.", [section("Les modérateurs", "Ce sont des membres du hub. Personne ne modère ses propres annonces.")], [["main form", PAGE_TITLE[1]!], "L'équipe de modération", "Deux personnes, c'est mieux qu'une."]),
  setting("settings-notebooks", "Les carnets du hub", ["\\/notebooks"], "Les carnets publiés et en préparation, côté équipe.", [section("Déposer un carnet", "« Nouveau carnet » sert pour un document déjà prêt.", "Les carnets proposés par les membres passent par l'atelier.")], [PAGE_TITLE, "Les carnets", "Et les liens vers l'équipe éditoriale et les sujets demandés."]),
  setting("settings-notebook-team", "L'équipe éditoriale", ["\\/notebook-team"], "Les personnes qui relisent et mettent en forme les carnets. Sans équipe, ce sont les admins du hub.", [section("Deux rôles", "Les relecteurs valident ou demandent une nouvelle version.", "Le ou la graphiste met en forme et publie.")], [["main form", PAGE_TITLE[1]!], "Relecteurs et graphiste", "Elles reçoivent les e-mails du circuit."]),
  setting("settings-notebook-requests", "Les sujets de carnets demandés", ["\\/notebook-requests"], "Les sujets que les membres aimeraient lire, avec leurs votes.", [section("Quoi en faire", "Cherche quelqu'un pour écrire les plus demandés, puis ferme la demande.")], [PAGE_TITLE, "Les demandes ouvertes", "Les plus votées en premier."]),
  setting("settings-mailboxes", "Boîtes mail", ["\\/mailboxes"], "Connecte les boîtes Google que l'équipe traite ensemble dans Mail.", [section("Connecter une boîte", "Clique sur « Connecter une boîte » et choisis l'adresse chez Google, avec son mot de passe à elle.", "My Semisto te montre l'adresse reconnue. Tu confirmes, puis tous ses emails arrivent, les plus récents d'abord."), section("Une boîte « À reconnecter »", "Google coupe l'accès quand le mot de passe de la boîte change. Clique sur « Reconnecter » : les emails manqués entre-temps sont rattrapés.")], [PAGE_TITLE, "Les boîtes connectées", "Leur nom, leur couleur et leur état."]),
  setting("settings-terranova", "Terranova", ["\\/terranova"], "Relie l'équipe du hub dans Semisto Terranova pour lire les discussions de ses cartes et y répondre dans la Messagerie.", [section("Relier l'équipe", "Dans Terranova, ouvre Admin, puis Équipes, et clique sur « Relier à My Semisto ». Copie la clé et colle-la ici.", "Les projets apparaissent dans la Messagerie, sous « Projets de design ». Chaque membre n'y voit que les cartes auxquelles il a accès."), section("Un membre ne voit pas les projets", "Terranova le reconnaît à son adresse e-mail. S'il y a un compte avec une autre adresse, il l'ajoute et la confirme dans son compte, sous « Mot de passe »."), section("« Clé refusée »", "La clé a été remplacée ou coupée dans Terranova. Crée-en une nouvelle et colle-la ici.")], [PAGE_TITLE, "L'équipe reliée", "Son nom et l'état du lien."]),
  setting("settings-google", "Google Agenda", ["\\/google-calendar"], "Envoie les événements du hub dans l'agenda Google de leurs participants.", [section("Avant d'allumer", "Ça va dans un seul sens : My Semisto écrit dans Google, jamais l'inverse.", "Une fois allumée, chaque création ou annulation part vraiment dans les agendas.")], [PAGE_TITLE, "Allumée ou éteinte", "Et le compte Google utilisé."]),
  setting("settings-nova-usage", "La consommation de Nova", ["\\/nova-usage"], "Ce que Nova a consommé dans ce hub, par jour, par projet et par tâche, avec le coût en euros.", [section("Lire ces chiffres", "Choisis une période, puis regarde ce qui pèse le plus.")], [MAIN_FORM, "La période", "Un mois donne une bonne idée."]),
  setting("settings-nova", "Nova", ["\\/nova"], "Ce que Nova sait du hub. Chaque savoir actif part avec elle dans chaque conversation.", [section("Bien l'aider", "Un savoir court et précis vaut mieux qu'un long texte.", "Un gabarit fixe la structure des comptes rendus.", "Le gabarit d'un type de réunion passe avant celui du hub.")], ['main section[aria-labelledby="nova-skills"]', "Ses savoirs", "Puis les gabarits de compte rendu et les dépôts."]),
  setting("settings-tokens", "Les jetons API du hub", ["\\/api-tokens"], "Tous les jetons qui ouvrent l'API sur ce hub, avec la personne qui les a créés.", [section("Faire le ménage", "Un jeton a les droits de la personne qui l'a créé.", "Le révoquer coupe tout de suite ce qui s'en sert.")], [PAGE_TITLE, "Les jetons", "Révoque ceux que personne ne reconnaît."]),
  setting("settings-adminland", "Adminland", ["\\/adminland"], "L'administration du hub : les admins, la consommation de Nova, les fusions de comptes, le design system.", [section("À qui c'est réservé", "Aux admins du hub. Deux ou trois suffisent.")], [['[data-testid="adminland-admins"]'], "Les admins", "Les personnes qui peuvent tout régler."]),
  setting("settings-exports", "Les exports", ["\\/exports"], "Une archive de tout le contenu du hub, à ouvrir dans un navigateur.", [section("Bon à savoir", "Elle reste téléchargeable 7 jours.", "Elle contient des données personnelles : ne la partage qu'avec qui doit la lire.", "La corbeille n'y est pas.")], ['main section[aria-labelledby="export-new-title"]', "Lancer un export", "Il se prépare en arrière-plan."]),
  setting("settings-trash", "La corbeille du hub", ["\\/trash"], "Tout ce qui a été jeté dans les projets du hub, du plus récent au plus ancien.", [section("Restaurer", "L'élément revient dans son projet, là où il était.")], ['main section[aria-labelledby="trash-items-title"]', "Les éléments", "Restaure ce qui n'aurait pas dû partir."]),
  setting("settings-emails", "Les e-mails envoyés", ["\\/emails"], "Le journal des e-mails partis du hub. Utile quand quelqu'un dit n'avoir rien reçu.", [section("Vérifier un envoi", "Cherche l'adresse de la personne, puis regarde le statut.", "« Envoyé » mais pas reçu ? Demande-lui de regarder ses indésirables.")], ['main form[aria-label="Filtrer les e-mails"]', "Filtrer", "Par adresse, par type ou par statut."]),
  {
    id: "people-merge",
    title: "Fusionner des personnes",
    matches: [hub("\\/people-merges"), network("people-merges")],
    intro: "Réunir deux comptes qui désignent la même personne. C'est définitif.",
    sections: [section("Avant de confirmer", "Le compte conservé reçoit tout l'historique de l'autre, qui disparaît.", "Lis bien le récapitulatif : on ne peut pas revenir en arrière.")],
    tour: [step(['[data-testid="fusion-gardee"]'], "La personne conservée", "Choisis le compte qu'elle utilise vraiment."), step(['[data-testid="fusion-absorbee"]'], "La personne absorbée", "Le compte en double, celui qui disparaîtra."), step(['[data-testid="fusion-recap"]'], "Le récapitulatif", "Ce qui va être déplacé.")],
  },
  {
    id: "network-hubs",
    title: "Le réseau des hubs",
    matches: [network("hubs")],
    intro: "Tous les hubs et leur activité, en chiffres seulement : jamais leur contenu. Réservé aux superadmins.",
    sections: [section("À faire d'ici", "Ouvrir un nouveau hub, ou regarder si l'un d'eux s'endort.")],
    tour: [step(['[data-testid="network-hubs-table"]', PAGE_TITLE[1]!], "Les hubs", "Ouvre une ligne pour ses chiffres."), step(['[data-testid="new-hub"]'], "Nouveau hub", "Prêt à l'emploi, avec son premier admin.")],
  },
  {
    id: "network-hub-new",
    title: "Ouvrir un hub",
    matches: [network("hubs\\/new")],
    intro: "Un hub prêt à l'emploi : son projet HQ, ses pôles et un admin invité par e-mail.",
    sections: [section("Ce qu'il faut", "Un nom, une langue, et l'adresse de la personne qui en prendra soin.")],
    tour: [step(MAIN_FORM, "Le nouveau hub", "L'identifiant se déduit du nom."), step(BREADCRUMB, "Revenir", "Le chemin te ramène au réseau des hubs.")],
  },
  {
    id: "network-hub",
    title: "Un hub du réseau",
    matches: [network("hubs\\/\\d+")],
    intro: "Les chiffres d'un hub : ses personnes, ses projets et son activité, sans jamais montrer son contenu.",
    sections: [section("Aider un hub", "Un hub peu actif a peut-être besoin d'un appel plus que d'un réglage.")],
    tour: [step(['[data-testid="hub-name"]', PAGE_TITLE[1]!], "Le hub", "Ses chiffres clés, en un coup d'œil.")],
  },
  {
    id: "network-nova",
    title: "Les savoirs de Nova pour tous les hubs",
    matches: [network("nova")],
    intro: "Ce que Nova sait partout, dans tous les hubs. Réservé aux superadmins.",
    sections: [section("Ici ou dans un hub ?", "Ici, ce qui vaut pour tout le monde. Le reste s'écrit dans les réglages du hub concerné.")],
    tour: [step(['[data-testid="network-nova-skills"]'], "Les savoirs du réseau", "Un sujet par savoir, écrit simplement.")],
  },
  {
    id: "network-impersonations",
    title: "Prendre l'identité d'une personne",
    matches: [network("impersonations")],
    intro: "Voir exactement ce que voit quelqu'un, pour l'aider. Réservé aux superadmins, et tout est noté au journal.",
    sections: [section("Avec tact", "Préviens la personne avant.", "Un bandeau rappelle que tu n'es pas toi : sors-en dès que tu as compris le problème.")],
    tour: [step(['[data-testid="prises-identite-recherche"]', '[data-testid="prises-identite"]'], "Chercher quelqu'un", "Par nom ou par adresse."), step(['[data-testid="prises-identite-journal"]'], "Le journal", "Qui, quand, combien de temps.")],
  },
];
