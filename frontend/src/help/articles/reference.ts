// Contacts, library readers, Playbook, reports, "everything", activity,
// drafts, bookmarks, hours, team tools, chatbots, welcome tour.
import {
  BREADCRUMB,
  COMMENTS,
  MAIN_FORM,
  PAGE_ACTIONS,
  PAGE_TITLE,
  SUBMIT,
  section,
  step,
  type HelpArticle,
} from "../types";

const contacts = (rest: string) => new RegExp(String.raw`^\/contacts${rest}$`);
const playbook = (rest: string) => new RegExp(String.raw`^\/playbook${rest}$`);
const reports = (rest: string) => new RegExp(String.raw`^\/rapports${rest}$`);
const tools = (rest: string) => new RegExp(String.raw`^\/outils${rest}$`);

const REPORTS_NAV = step(
  ['[data-testid="rapports-nav"]'],
  "Les autres rapports",
  "Échéances, retards, débit, heures, frise, finances, collines.",
);
const PERSON = step(
  ['[data-testid="rapport-personne"]'],
  "La personne",
  "Toi d'abord. Change de nom pour voir quelqu'un d'autre.",
);

export const REFERENCE_ARTICLES: HelpArticle[] = [
  {
    id: "contacts",
    title: "Les contacts",
    matches: [contacts("")],
    intro:
      "Toutes les personnes et organisations que Semisto connaît : clients, participant·es, partenaires, fournisseurs.",
    sections: [
      section(
        "Retrouver quelqu'un",
        "Choisis Personnes ou Organisations, puis filtre par étiquette ou par accès à My Semisto.",
      ),
      section(
        "Garder un carnet propre",
        "Avant de créer une fiche, vérifie qu'elle n'existe pas déjà.",
        "« Doublons » repère les fiches qui se ressemblent.",
        "« Promouvoir en membre » fait entrer la personne au registre de l'association.",
      ),
    ],
    tour: [
      step(
        PAGE_ACTIONS,
        "Créer, exporter, nettoyer",
        "Nouveau contact, export CSV, doublons et fusion.",
      ),
      step(
        ['main nav[aria-label*="amille"]', '[data-testid="contacts-compte"]'],
        "Personnes ou organisations",
        "Avec le nombre de fiches.",
      ),
      step(
        ['[data-testid="contacts-ligne"]', "main table"],
        "La liste",
        "Clique sur un nom pour ouvrir la fiche.",
      ),
    ],
  },
  {
    id: "contact-requests",
    title: "Les demandes",
    matches: [contacts("\\/requests")],
    intro:
      "Tout ce qui arrive au collectif, du premier contact à l'offre gagnée ou perdue. Les demandes du Design Lab se suivent dans Terranova.",
    sections: [
      section(
        "Suivre une demande",
        "Ouvre-la pour changer son statut, sa porteuse ou son porteur, son origine et son montant.",
        "« Ça m'intéresse » dit qu'on aimerait y prendre part sans la porter.",
      ),
      section(
        "La classer",
        "« Gagnée », « Sans suite » ou « Perdue… », qui demande la raison : elle sert à comprendre ce qu'on perd.",
      ),
    ],
    tour: [
      step(
        PAGE_ACTIONS,
        "Liste ou colonnes",
        "Les colonnes rangent les demandes par statut. « Nouvelle demande » en ouvre une.",
      ),
      step(
        ['[aria-label="Demandes"][role="group"]'],
        "En cours, gagnées, perdues",
        "Avec le nombre de demandes de chaque vue.",
      ),
      step(
        ["main table", "main ul"],
        "Les demandes",
        "Clique sur une demande pour l'ouvrir.",
      ),
    ],
  },
  {
    id: "contact-follow-ups",
    title: "Les relances",
    matches: [contacts("\\/follow-ups")],
    intro:
      "Les offres sans nouvelles depuis 14 jours. Rien ne part tout seul vers le client : sa porteuse ou son porteur reçoit une notification, une seule fois.",
    sections: [
      section(
        "Trois gestes",
        "« Noter la relance » écrit l'échange sur la fiche et relance le délai de 14 jours.",
        "« Reporter » la fait revenir à la date choisie.",
        "« Sans suite » la classe.",
      ),
    ],
    tour: [
      step(
        ['[aria-label="Relances"][role="group"]'],
        "À moi ou toute l'équipe",
        "Tes relances, ou celles de tout le collectif.",
      ),
      step(["main ul"], "Les offres à relancer", "Les plus anciennes d'abord."),
    ],
  },
  {
    id: "contacts-to-complete",
    title: "Les fiches à compléter",
    matches: [contacts("\\/to-complete")],
    intro:
      "Ce que My Semisto sait déjà de nos contacts et qui manque sur leur fiche : leur organisation d'abord, puis leur nom, leur téléphone et leur commune. La liste est refaite chaque nuit.",
    sections: [
      section(
        "D'où ça vient",
        "Du domaine de leur adresse, de leurs inscriptions, et des signatures des emails reçus dans les boîtes partagées. Une boîte personnelle n'est jamais lue.",
      ),
      section(
        "Trois gestes",
        "« Ajouter » l'écrit sur la fiche, sans jamais remplacer ce qui s'y trouve.",
        "Le crayon corrige avant d'ajouter.",
        "« Ignorer » l'écarte pour de bon.",
      ),
    ],
    tour: [
      step(
        ['[aria-label="Où en sont les fiches"]'],
        "Où on en est",
        "La part des personnes dont on connaît l'organisation, l'email, le téléphone et la commune.",
      ),
      step(
        ['[aria-label="Filtrer"][role="group"]'],
        "Un genre à la fois",
        "Choisis un genre pour tout ajouter d'un coup, une fois la liste relue.",
      ),
    ],
  },
  {
    id: "contact-dashboard",
    title: "Le tableau de bord des demandes",
    matches: [contacts("\\/dashboard")],
    intro:
      "Les demandes d'une année : combien sont arrivées, combien sont gagnées ou perdues, pourquoi, et combien de temps on a mis pour rappeler.",
    sections: [
      section(
        "Lire les chiffres",
        "Une demande compte dans l'année où elle est arrivée.",
        "La réussite se lit sur les demandes tranchées : une demande en cours n'est ni gagnée ni perdue.",
        "Le délai avant le premier contact court jusqu'au premier appel, rendez-vous, e-mail ou visite noté sur la demande, ou jusqu'à ce qu'elle quitte « Nouvelle ».",
        "Les demandes du Design Lab se comptent dans Terranova.",
      ),
    ],
    tour: [step(['[aria-label="Demandes reçues par mois"]'], "Par mois", "Survole un mois pour voir son détail.")],
  },
  {
    id: "contact-lists",
    title: "Les listes réseau",
    matches: [contacts("\\/lists(\\/\\d+)?")],
    intro:
      "Les entrepreneurs de jardin, propriétaires, porteurs de projet, pépinières, communes et relais du collectif, chacun avec son savoir-faire et sa commune sur la carte.",
    sections: [
      section(
        "Trouver la bonne personne",
        "Filtre par savoir-faire ou par province.",
        "« Près de la demande » classe la liste du plus proche au plus loin de la personne qui demande.",
        "« Ajouter à la demande » écrit son nom sur la fiche de la personne qui demande. Rien n'est envoyé à personne.",
      ),
      section(
        "Ce que montre la carte",
        "La commune de chacun, jamais son adresse. Une personne sans commune prend celle de son organisation.",
        "Les admins du hub créent, renomment et colorent les listes, et choisissent leurs savoir-faire.",
      ),
    ],
    tour: [
      step(['[aria-label^="Membres"]'], "Les membres", "Clique une carte pour la voir sur la carte."),
      step(['[data-testid="network-map"]'], "La carte", "Une épingle par commune, la demande en drapeau."),
    ],
  },
  {
    id: "contact-form",
    title: "Remplir une fiche contact",
    matches: [contacts("\\/nouveau"), contacts("\\/\\d+\\/modifier")],
    intro:
      "Une personne ou une organisation : ses coordonnées, ses étiquettes et les notes de l'équipe.",
    sections: [
      section(
        "Les champs qui comptent",
        "L'adresse e-mail relie la personne à ses inscriptions et à son compte.",
        "Le numéro de TVA sert aux factures et au listing clients.",
        "Les étiquettes permettent de retrouver tout un groupe.",
      ),
    ],
    tour: [
      step(
        MAIN_FORM,
        "La fiche",
        "Un nom et une adresse suffisent pour commencer.",
      ),
      step(SUBMIT, "Enregistrer", "La fiche rejoint les contacts du hub."),
    ],
  },
  {
    id: "contacts-duplicates",
    title: "Les doublons",
    matches: [contacts("\\/doublons")],
    intro: "Les fiches qui désignent sans doute la même personne, regroupées.",
    sections: [
      section(
        "Traiter un groupe",
        "Choisis la fiche à garder, coche celles à absorber, puis fusionne.",
        "La fiche gardée reçoit tout l'historique des autres.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="doublons-groupes"]', PAGE_TITLE[1]!],
        "Les groupes",
        "En cas de doute, ouvre les deux fiches avant de fusionner.",
      ),
      step(
        PAGE_ACTIONS,
        "Fusionner à la main",
        "Pour deux fiches que l'écran n'a pas rapprochées.",
      ),
    ],
  },
  {
    id: "contacts-merge",
    title: "Fusionner des contacts",
    matches: [contacts("\\/fusion")],
    intro:
      "Réunir deux fiches en une. La première disparaît, la seconde reçoit tout son historique.",
    sections: [
      section(
        "Dans l'ordre",
        "Choisis d'abord la fiche en double, celle qui disparaîtra.",
        "Choisis ensuite celle à garder.",
        "Vérifie bien : la fiche absorbée est supprimée.",
      ),
    ],
    tour: [
      step(PAGE_TITLE, "D'abord le double", "Puis la fiche qui reste."),
      step(
        ['[data-testid="fusion-lancer"]'],
        "Fusionner",
        "Seulement quand tu es sûr·e.",
      ),
    ],
  },
  {
    id: "contact",
    title: "Une fiche contact",
    matches: [contacts("\\/\\d+")],
    intro:
      "Tout ce qu'on sait d'une personne ou d'une organisation : coordonnées, étiquettes, activités, notes et échanges.",
    sections: [
      section(
        "À faire d'ici",
        "Corriger ses coordonnées : la correction vaut partout.",
        "Laisser une note ou un commentaire, visibles de l'équipe seulement.",
      ),
    ],
    tour: [
      step(PAGE_TITLE, "La fiche", "Coordonnées et étiquettes."),
      step(PAGE_ACTIONS, "Modifier", "Et les autres gestes sur la fiche."),
      step(
        COMMENTS,
        "Les commentaires",
        "Le fil de l'équipe à propos de ce contact.",
      ),
    ],
  },
  {
    id: "library-trash",
    title: "La corbeille de la Bibliothèque",
    matches: [/^\/bibliotheque\/corbeille$/],
    intro:
      "Chaque élément y reste 30 jours, puis il part pour de bon, sauf si tu le restaures.",
    sections: [
      section(
        "Restaurer",
        "L'élément revient dans son dossier, avec ses commentaires.",
      ),
    ],
    tour: [
      step(
        ['[data-help="library-tree"]'],
        "Les dossiers",
        "Pour revenir à la Bibliothèque.",
      ),
      step(
        PAGE_TITLE,
        "Les éléments jetés",
        "Restaure ce qui n'aurait pas dû partir.",
      ),
    ],
  },
  {
    id: "library-item",
    title: "Un document de la Bibliothèque",
    matches: [/^\/bibliotheque\/(documents|fichiers|liens)\/\d+$/],
    intro:
      "Un document, un fichier ou un lien, ouvert dans la Bibliothèque avec ses détails et ses commentaires.",
    sections: [
      section(
        "À faire d'ici",
        "Lire, télécharger ou modifier, selon tes droits.",
        "Commenter pour proposer une correction.",
        "Déplacer ou renommer depuis le menu.",
      ),
    ],
    tour: [
      step(
        PAGE_TITLE,
        "Le document",
        "Et son dossier, dans le chemin juste au-dessus.",
      ),
      step(
        ['main [aria-labelledby="details-titre"]'],
        "Les détails",
        "Qui l'a déposé, quand, et qui y a accès.",
      ),
      step(
        COMMENTS,
        "Les commentaires",
        "Une question, une correction : écris-la ici.",
      ),
    ],
  },
  {
    id: "playbook",
    title: "Le Playbook",
    matches: [playbook("")],
    intro:
      "Notre vision, notre façon de travailler, notre stratégie et notre gouvernance : tout ce qu'il faut savoir pour agir chez Semisto.",
    sections: [
      section(
        "Par où commencer",
        "Les pages à lire en premier sont signalées.",
        "Une page t'interpelle ? Commente-la pour proposer une modification.",
      ),
      section(
        "Qui écrit",
        "Les admins du hub créent les chapitres. Les co-auteurs d'un chapitre écrivent ses pages.",
      ),
    ],
    tour: [
      step(
        ['main nav[aria-label="Sommaire du Playbook"]', PAGE_TITLE[1]!],
        "Le sommaire",
        "Chapitre par chapitre.",
      ),
      step(
        [
          '[data-testid="playbook-a-lire"]',
          'main section[aria-labelledby="t-a-lire"]',
        ],
        "À lire",
        "Ce que tu n'as pas encore lu.",
      ),
    ],
  },
  {
    id: "playbook-trash",
    title: "La corbeille du Playbook",
    matches: [playbook("\\/corbeille")],
    intro:
      "Les chapitres et les pages supprimés. Ils restent ici sans limite de temps.",
    sections: [
      section(
        "Restaurer",
        "Un clic suffit : le chapitre revient avec ses pages.",
      ),
    ],
    tour: [
      step(
        PAGE_TITLE,
        "Rien n'est perdu",
        "Restaure ce dont on a encore besoin.",
      ),
    ],
  },
  {
    id: "playbook-write",
    title: "Écrire dans le Playbook",
    matches: [
      playbook("\\/chapitres\\/nouveau"),
      playbook("\\/chapitres\\/\\d+\\/modifier"),
      playbook("\\/chapitres\\/\\d+\\/pages\\/nouvelle"),
      playbook("\\/pages\\/\\d+\\/modifier"),
    ],
    intro:
      "Un chapitre rassemble des pages sur un même sujet. Une page répond à une seule question.",
    sections: [
      section(
        "Écrire une page",
        "Un lien YouTube ou Vimeo seul sur sa ligne devient la vidéo.",
        "Tant qu'elle n'est pas publiée, toute l'équipe ne la voit pas.",
        "Une date de relecture te rappellera de la remettre à jour.",
      ),
      section(
        "Les co-auteurs",
        "Ils peuvent ajouter, modifier et supprimer les pages du chapitre.",
      ),
    ],
    tour: [
      step(MAIN_FORM, "Le texte", "Des phrases courtes, un exemple concret."),
      step(
        SUBMIT,
        "Enregistrer",
        "Chaque version est gardée dans l'historique.",
      ),
    ],
  },
  {
    id: "playbook-history",
    title: "L'historique d'une page",
    matches: [playbook("\\/pages\\/\\d+\\/historique")],
    intro:
      "Toutes les versions d'une page du Playbook, avec leur auteur et leur date.",
    sections: [
      section(
        "Pourquoi la garder",
        "Pour comprendre comment une règle a évolué, et qui l'a changée.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="playbook-version"]', PAGE_TITLE[1]!],
        "Les versions",
        "De la plus récente à la première.",
      ),
    ],
  },
  {
    id: "playbook-page",
    title: "Lire le Playbook",
    matches: [playbook("\\/(chapitres|pages)\\/\\d+")],
    intro:
      "Un chapitre et ses pages. Le sommaire te suit pour passer de l'une à l'autre.",
    sections: [
      section(
        "Faire évoluer une page",
        "Commente-la : c'est ainsi qu'on propose un changement.",
        "Tu en es co-auteur ? Tu peux la modifier directement.",
      ),
    ],
    tour: [
      step(
        ['main nav[aria-label="Sommaire du Playbook"]'],
        "Le sommaire",
        "Pour changer de page.",
      ),
      step(PAGE_TITLE, "La page", "Prends le temps de la lire."),
      step(
        ['main section[aria-labelledby="t-discussion"]'],
        "La discussion",
        "Une question ou une proposition : écris-la ici.",
      ),
    ],
  },
  {
    id: "report-upcoming",
    title: "Ce qui arrive à échéance",
    matches: [reports("\\/a-venir")],
    intro:
      "Le travail ouvert qui arrive à échéance dans les 14 prochains jours, dans les projets que tu peux voir.",
    sections: [
      section(
        "À quoi il sert",
        "À préparer la semaine en équipe : qui fait quoi, et ce qui n'a encore personne.",
      ),
    ],
    tour: [
      step(
        ['main ul[aria-label="Travail à venir"]', PAGE_TITLE[1]!],
        "Dans l'ordre des dates",
        "Clique sur une ligne pour l'ouvrir.",
      ),
      REPORTS_NAV,
    ],
  },
  {
    id: "report-late",
    title: "Ce qui est en retard",
    matches: [reports("\\/retards")],
    intro:
      "Le travail dont l'échéance est passée, du plus récent au plus ancien.",
    sections: [
      section(
        "Quoi en faire",
        "Faire, reporter ou abandonner : une échéance dépassée depuis des mois n'aide personne.",
      ),
    ],
    tour: [
      step(
        ['main section[data-testid^="retard-"]', PAGE_TITLE[1]!],
        "Par ancienneté",
        "Commence par ce qui vient de glisser.",
      ),
      REPORTS_NAV,
    ],
  },
  {
    id: "report-unassigned",
    title: "Ce que personne n'a pris",
    matches: [reports("\\/non-assignes")],
    intro:
      "Le travail ouvert sans personne dessus. Un bon point de départ pour une réunion d'équipe.",
    sections: [
      section(
        "Quoi en faire",
        "Ouvre une ligne et assigne quelqu'un, ou prends-la.",
      ),
    ],
    tour: [
      step(
        ['main ul[aria-label="Travail non assigné"]', PAGE_TITLE[1]!],
        "À répartir",
        "Certaines tâches attendent juste un nom.",
      ),
      REPORTS_NAV,
    ],
  },
  {
    id: "report-person-tasks",
    title: "Les tâches d'une personne",
    matches: [reports("\\/taches"), /^\/people\/\d+\/tasks$/],
    intro:
      "Le travail ouvert assigné à une personne, dans les projets que tu peux voir.",
    sections: [
      section(
        "À quoi il sert",
        "À préparer un point à deux, ou à voir si quelqu'un porte trop.",
      ),
    ],
    tour: [
      PERSON,
      step(
        ['main ul[aria-label*="assigné"]', PAGE_TITLE[1]!],
        "Son travail ouvert",
        "Avec le projet et l'échéance.",
      ),
      REPORTS_NAV,
    ],
  },
  {
    id: "report-person-activity",
    title: "L'activité d'une personne",
    matches: [
      reports("\\/activite"),
      /^\/my\/activity$/,
      /^\/people\/\d+\/activity$/,
    ],
    intro:
      "Ce qu'une personne a fait dans les projets du hub que tu peux voir, jour après jour.",
    sections: [
      section(
        "À quoi ça sert",
        "À te souvenir de ta semaine, ou à reprendre le fil après une absence.",
        "Ce n'est pas un outil de contrôle : le temps se note dans les heures.",
      ),
    ],
    tour: [
      PERSON,
      step(
        ['[data-testid="activite-periode"]'],
        "La période",
        "Les 7, 30 ou 90 derniers jours.",
      ),
      step(
        ["main form"],
        "Filtrer",
        "Par mot, pour retrouver un moment précis.",
      ),
    ],
  },
  {
    id: "report-throughput",
    title: "Le débit",
    matches: [reports("\\/debit")],
    intro:
      "Le travail créé et le travail terminé. Est-ce qu'on en ouvre plus qu'on n'en finit ?",
    sections: [
      section(
        "Lire le graphique",
        "Si les créations dépassent longtemps les fins, il est temps de trier.",
        "Le détail jour par jour est sous le graphique.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="debit-graphique"]'],
        "Créés et terminés",
        "La tendance compte plus que le chiffre d'un jour.",
      ),
      REPORTS_NAV,
    ],
  },
  {
    id: "report-hours",
    title: "Les feuilles de temps",
    matches: [reports("\\/timesheets")],
    intro:
      "Les heures de l'équipe, par personne et par projet, avec la part facturée et la part bénévole.",
    sections: [
      section(
        "Filtrer",
        "Une plage de dates, une personne, un projet, ou les trois à la fois.",
      ),
    ],
    tour: [
      step(
        ['main form[aria-label="Filtres du rapport"]'],
        "Les filtres",
        "Commence par la période.",
      ),
      step(
        ['[data-testid="timesheets-ratio"]'],
        "Facturé et bénévole",
        "L'équilibre sur la période.",
      ),
      step(
        ['[data-testid="timesheets-par-personne"]'],
        "Par personne",
        "Et par projet, juste après.",
      ),
    ],
  },
  {
    id: "report-timeline",
    title: "La frise des projets",
    matches: [reports("\\/frise")],
    intro:
      "Les jalons de tous les projets sur les semaines passées et à venir.",
    sections: [
      section(
        "Se déplacer",
        "Les flèches avancent de quatre semaines.",
        "Élargis la fenêtre pour voir jusqu'à six mois.",
      ),
    ],
    tour: [
      step(
        ['main [aria-label="Fenêtre de la frise"]'],
        "La fenêtre",
        "Avance, recule, reviens à aujourd'hui.",
      ),
      step(
        ['[data-testid="frise"]'],
        "Les projets",
        "« Voir les jalons » déplie le détail.",
      ),
      REPORTS_NAV,
    ],
  },
  {
    id: "report-finances",
    title: "Les finances par pôle et par projet",
    matches: [reports("\\/finances")],
    intro:
      "Recettes, dépenses et solde de l'exercice, hors TVA : global, par pôle et par projet.",
    sections: [
      section(
        "Bon à savoir",
        "Une dépense posée sur plusieurs pôles se partage à parts égales.",
        "Le bilan des activités vit dans Academy.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="finances-annee"]'],
        "L'exercice",
        "Compare une année à l'autre.",
      ),
      step(
        ['[data-testid="finances-par-pole"]'],
        "Par pôle",
        "Et par projet, juste après.",
      ),
      REPORTS_NAV,
    ],
  },
  {
    id: "report-hills",
    title: "Les collines",
    matches: [reports("\\/collines")],
    intro:
      "Où en sont les listes suivies sur une colline : on grimpe tant qu'on cherche, on descend quand on sait comment faire.",
    sections: [
      section(
        "La faire vivre",
        "Déplace le point dans la liste de tâches, avec un mot sur ce qui a changé.",
      ),
    ],
    tour: [
      step(
        PAGE_TITLE,
        "Les collines du hub",
        "Un point qui ne bouge plus mérite une question.",
      ),
      REPORTS_NAV,
    ],
  },
  {
    id: "reports",
    title: "Les rapports",
    matches: [reports("")],
    intro:
      "Une synthèse de ce qui se passe dans le hub, avec les projets que tu peux voir.",
    sections: [
      section(
        "Lequel ouvrir ?",
        "Préparer la semaine : « À venir » et « Non assignés ».",
        "Faire le ménage : « En retard ».",
        "Voir où passe le temps : « Feuilles de temps ».",
      ),
    ],
    tour: [
      REPORTS_NAV,
      step(
        ['main ul[aria-label="Heures par projet"]', PAGE_TITLE[1]!],
        "Les heures par projet",
        "Une première idée de là où va l'énergie.",
      ),
    ],
  },
  {
    id: "everything",
    title: "Tout",
    matches: [/^\/everything(\/[^/]+)?$/],
    intro:
      "Tous les messages, documents, tâches et commentaires de tes projets, au même endroit.",
    sections: [
      section(
        "Quand l'utiliser",
        "Tu te souviens d'un contenu, pas du projet où il se trouve.",
        "Pour chercher un mot précis, la recherche va plus vite.",
      ),
    ],
    tour: [
      step(
        [
          '[data-testid="tout-lanceur"]',
          '[data-testid="tout-liste"]',
          PAGE_TITLE[1]!,
        ],
        "Choisis un type",
        "Messages, documents, tâches ou commentaires.",
      ),
    ],
  },
  {
    id: "activity-feed",
    title: "Le fil d'activité",
    matches: [/^\/activity\/fil$/],
    intro:
      "Tout ce qui s'est passé dans le hub, jour par jour, dans les projets que tu peux voir.",
    sections: [
      section(
        "Filtrer",
        "Un projet ou une personne à la fois.",
        "Pour l'essentiel sans le détail, reviens à « Activité ».",
      ),
    ],
    tour: [
      step(
        ['main form[aria-label="Filtrer l\'activité"]'],
        "Filtrer",
        "Par projet ou par personne.",
      ),
      step(
        ['main section[aria-label="Activité du hub"]'],
        "Le fil",
        "Clique sur une ligne pour ouvrir le contenu.",
      ),
    ],
  },
  {
    id: "activity",
    title: "L'essentiel de l'activité",
    matches: [/^\/activity$/],
    intro:
      "Ce qui compte sur la période : les messages publiés, les événements tenus, les tâches terminées, les heures.",
    sections: [
      section(
        "Au retour d'une absence",
        "Choisis 14 ou 30 jours : tu retrouves le fil en deux minutes.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="essentiel-periodes"]'],
        "La période",
        "Les 7, 14 ou 30 derniers jours.",
      ),
      step(
        ['[data-testid="essentiel-chiffres"]'],
        "En chiffres",
        "Chaque chiffre a son détail plus bas.",
      ),
      step(
        ['[data-testid="essentiel-messages"]'],
        "Les messages",
        "Ceux que tu n'as peut-être pas lus.",
      ),
      step(
        ['[data-testid="essentiel-taches"]'],
        "Les tâches terminées",
        "Une occasion de dire merci.",
      ),
    ],
  },
  {
    id: "my-hours",
    title: "Tes heures",
    matches: [/^\/my\/timesheets$/],
    intro:
      "Le temps que tu as noté, facturé ou bénévole, sur la période de ton choix.",
    sections: [
      section(
        "Noter ses heures",
        "« Nouveau timesheet » : le projet, la durée, et un mot sur ce que tu as fait.",
        "Les kilomètres ne se notent que si c'est toi qui conduis.",
        "Les heures de projets design se notent plutôt dans Terranova.",
      ),
    ],
    tour: [
      step(PAGE_ACTIONS, "Noter du temps", "Le jour même, c'est plus juste."),
      step(
        ['main nav[aria-label="Période"]'],
        "La période",
        "Ce mois-ci, ce trimestre, cette année.",
      ),
      step(
        ['[data-testid="mes-heures-ratio"]'],
        "Facturé et bénévole",
        "Ton équilibre sur la période.",
      ),
    ],
  },
  {
    id: "hours-edit",
    title: "Corriger une ligne d'heures",
    matches: [/^\/timesheets\/\d+\/edit$/],
    intro:
      "Change la durée, le projet, la date ou le descriptif d'une ligne que tu as notée.",
    sections: [
      section(
        "Bon à savoir",
        "Des kilomètres déjà remboursés ne se modifient plus.",
        "Une ligne supprimée va à la corbeille.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="timesheet-edit-form"]'],
        "La ligne",
        "Une demi-heure s'écrit 0,5.",
      ),
    ],
  },
  {
    id: "bookmarks",
    title: "Tes signets",
    matches: [/^\/bookmarks$/],
    intro:
      "Ce que tu as mis de côté pour y revenir : un message, une tâche, un commentaire, un mail, un contact.",
    sections: [
      section(
        "En poser un",
        "Depuis le menu ••• du contenu, ou l'icône marque-page d'un mail ou de la fiche d'un contact. Toi seul·e vois tes signets.",
      ),
    ],
    tour: [
      step(PAGE_TITLE, "Tes signets", "Retire ceux qui ont fait leur temps."),
    ],
  },
  {
    id: "draft",
    title: "Un brouillon",
    matches: [/^\/brouillons\/(nouveau|\d+)$/],
    intro:
      "Écris maintenant, choisis où le publier plus tard. Toi seul·e le vois.",
    sections: [
      section(
        "Le publier",
        "Quand il est prêt, choisis le projet : il devient un message.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="brouillon-libre"]'],
        "Ton texte",
        "Le titre peut attendre.",
      ),
      step(SUBMIT, "Enregistrer", "Il t'attend dans « Mes brouillons »."),
    ],
  },
  {
    id: "drafts",
    title: "Tes brouillons",
    matches: [/^\/brouillons$/],
    intro: "Les messages et documents que tu as commencés sans les publier.",
    sections: [
      section(
        "Reprendre",
        "Ouvre un brouillon pour continuer là où tu t'étais arrêté·e.",
        "Un brouillon sans destination se publie où tu veux, plus tard.",
      ),
    ],
    tour: [
      step(
        PAGE_TITLE,
        "Tes textes en cours",
        "Toi seul·e les vois, tant que tu ne les publies pas.",
      ),
    ],
  },
  {
    id: "draft-shared",
    title: "Un brouillon partagé avec toi",
    matches: [/^\/brouillons\/partage\/[^/]+$/],
    intro:
      "Quelqu'un te montre son texte avant de le publier, pour avoir ton avis.",
    sections: [
      section(
        "Ton rôle",
        "Lis-le, puis dis ce que tu en penses à la personne. Le texte n'est pas encore publié.",
      ),
    ],
    tour: [
      step(
        [
          '[data-testid="partage-badge"]',
          '[data-testid="partage-titre"]',
          PAGE_TITLE[1]!,
        ],
        "Pas encore publié",
        "Garde-le pour toi en attendant.",
      ),
      step(
        ['[data-testid="partage-corps"]'],
        "Le texte",
        "Tel qu'il sera publié.",
      ),
    ],
  },
  {
    id: "team-tools",
    title: "Les outils d'équipe",
    matches: [tools("")],
    intro:
      "Des petits outils pour s'organiser à plusieurs, en dehors des projets.",
    sections: [
      section(
        "Les sondages",
        "Trouver une date ou recueillir des avis, avec un lien ouvert à tout le monde.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="outils"]'],
        "Les outils",
        "Clique sur un outil pour l'ouvrir.",
      ),
    ],
  },
  {
    id: "polls",
    title: "Les sondages",
    matches: [tools("\\/sondages")],
    intro:
      "Trouver une date ou recueillir des avis. Tout le monde peut répondre, avec ou sans compte.",
    sections: [
      section(
        "Deux sortes",
        "Une date à trouver : chacun répond oui, peut-être ou non.",
        "Des réponses libres : chacun écrit quelques mots.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="nouveau-sondage"]', ...PAGE_ACTIONS],
        "Nouveau sondage",
        "Une question, un lien : c'est prêt en une minute.",
      ),
      step(
        ['[data-testid="sondages"]', '[data-testid="sondages-vide"]'],
        "Les sondages",
        "Ouverts et clos, avec le nombre de réponses.",
      ),
    ],
  },
  {
    id: "poll-form",
    title: "Préparer un sondage",
    matches: [tools("\\/sondages\\/(nouveau|\\d+\\/modifier)")],
    intro: "Une question, des propositions, puis un lien à partager.",
    sections: [
      section(
        "Un conseil",
        "Propose peu de dates, mais de vraies dates.",
        "Les personnes invitées voient un rappel sur leur accueil tant qu'elles n'ont pas répondu.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="choix-sorte"]', "main form"],
        "Que veux-tu demander ?",
        "Une date, ou des réponses libres.",
      ),
    ],
  },
  {
    id: "poll",
    title: "Un sondage",
    matches: [tools("\\/sondages\\/\\d+")],
    intro:
      "Les réponses reçues, et le lien à partager pour en recevoir d'autres.",
    sections: [
      section(
        "Répondre",
        "Tu peux corriger ta réponse tant que le sondage est ouvert.",
      ),
      section(
        "Partager",
        "Le lien marche par e-mail, par message ou sur le site, sans compte.",
      ),
      section("Conclure", "Clos le sondage quand la décision est prise."),
    ],
    tour: [
      step(
        [
          '[data-testid="sondage-repondre"]',
          'main section[aria-labelledby="sondage-repondre"]',
        ],
        "Ta réponse",
        "Oui, peut-être ou non.",
      ),
      step(
        [
          '[data-testid="sondage-partage"]',
          'main section[aria-labelledby="sondage-partage"]',
        ],
        "Le lien",
        "Copie-le et envoie-le.",
      ),
      step(
        [
          '[data-testid="sondage-tableau"]',
          'main section[aria-labelledby="sondage-reponses"]',
        ],
        "Les réponses",
        "La meilleure date saute aux yeux.",
      ),
    ],
  },
  {
    id: "chatbots",
    title: "Les chatbots d'un salon",
    matches: [/^\/chats\/\d+\/chatbots$/],
    intro:
      "Un chatbot laisse un service extérieur écrire dans ce salon : un déploiement, une alerte, un formulaire.",
    sections: [
      section(
        "Le brancher",
        "Donne-lui un nom, puis colle son URL dans le service qui doit écrire.",
        "L'URL est un secret. Si elle circule, régénère-la : l'ancienne cesse aussitôt de fonctionner.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="chatbot-ajouter"]', '[data-testid="chatbots"]'],
        "Ajouter un chatbot",
        "Un nom qui dit d'où viennent les messages.",
      ),
      step(
        ['[data-testid="chatbot-ligne"]'],
        "Les chatbots en place",
        "Copie l'URL, ou retire celui qui ne sert plus.",
      ),
    ],
  },
  {
    id: "welcome",
    title: "La visite de bienvenue",
    matches: [/^\/bienvenue(\/[^/]+)?$/],
    intro:
      "Quelques étapes pour découvrir My Semisto : tes projets, Nova, les outils et les réunions.",
    sections: [
      section(
        "À ton rythme",
        "Passe une étape si elle ne te sert pas encore.",
        "Ensuite, le « ? » de la barre t'explique chaque écran.",
      ),
    ],
    tour: [
      step(
        ['[data-testid="bienvenue-etape"]', '[data-testid="bienvenue"]'],
        "Une étape à la fois",
        "Lis, regarde, puis passe à la suivante.",
      ),
      step(
        [
          '[data-testid="bienvenue-suivant"]',
          '[data-testid="bienvenue-finir"]',
        ],
        "Continuer",
        "Ou termine la visite.",
      ),
    ],
  },
  {
    id: "school-holidays",
    title: "Les congés scolaires",
    matches: [/^\/conges-scolaires$/],
    intro:
      "Les vacances et congés scolaires, affichés sur l'agenda et sur la frise d'Academy.",
    sections: [
      section(
        "Pourquoi les noter",
        "Pour éviter de poser une activité pendant les vacances, ou au contraire viser juste.",
        "Une date de fin vide veut dire : un seul jour.",
      ),
    ],
    tour: [
      step(MAIN_FORM, "Ajouter une période", "Du, au, et un nom clair."),
      step(BREADCRUMB, "Revenir", "Le chemin te ramène aux réglages du hub."),
    ],
  },
];
