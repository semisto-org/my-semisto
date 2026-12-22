// Projects and their tools: the list, a project's home, people, settings,
// tasks, messages, documents, card tables, retrospectives, reporting.
import { BREADCRUMB, COMMENTS, ITEM_GESTURES, PAGE_ACTIONS, PAGE_TITLE, PROJECT_TABS, step, type HelpArticle } from "../types";

const P = String.raw`^\/projets\/\d+`;
const path = (rest: string) => new RegExp(`${P}${rest}$`);

export const PROJECT_ARTICLES: HelpArticle[] = [
  {
    id: "projects",
    title: "Les projets",
    matches: [/^\/projets$/, /^\/projets\/dossiers\/\d+$/],
    intro: "Tous les projets du hub auxquels tu as accès : un chantier de forêt comestible, une formation, un cercle, une équipe.",
    sections: [
      {
        title: "Retrouver un projet",
        points: [
          "HQ, en haut, est le projet de tout le hub : annonces, documents communs, tâches partagées.",
          "Mets un projet en favori (l'étoile, sur sa page) pour le garder en tête de liste.",
          "Range les projets dans des dossiers pour qu'on s'y retrouve.",
        ],
      },
      {
        title: "Créer",
        points: [
          "« Nouveau projet » : un nom, un type (Design, Standard…) et les personnes à inviter. Tu peux partir d'un modèle.",
          "Un projet terminé s'archive : il sort de la liste mais reste consultable dans « Projets archivés ».",
        ],
      },
    ],
    tour: [
      step(PAGE_ACTIONS, "Créer", "« Nouveau projet » ou « Nouveau dossier » pour ranger les projets."),
      step(['[data-testid="home-hq-band"]'], "HQ", "Le projet de tout le hub, ouvert à toutes et tous."),
      step(['main section:has(> #t-projets)', "main section"], "Tes projets", "Ouvre un projet pour voir ses outils : tâches, messages, documents…"),
    ],
  },
  {
    id: "project-new",
    title: "Nouveau projet",
    matches: [/^\/projets\/nouveau$/],
    intro: "Un projet rassemble des personnes et des outils autour d'un même travail.",
    sections: [
      {
        title: "Bien démarrer",
        points: [
          "Le type règle les outils proposés : un projet Design reçoit ce qu'il faut pour un client, un projet Standard reste simple.",
          "Partir d'un modèle recopie ses listes de tâches, ses documents et ses outils.",
          "L'accès : sur invitation, ou ouvert à tout le hub.",
        ],
      },
    ],
    tour: [
      step(["main form"], "Le projet", "Un nom, un type et, si tu veux, un modèle de départ."),
      step(['main form button[type="submit"]'], "Créer", "Le projet s'ouvre, prêt à accueillir les personnes et les outils."),
    ],
  },
  {
    id: "projects-archived",
    title: "Les projets archivés",
    matches: [/^\/projets\/archives$/],
    intro: "Les projets terminés. Rien n'est perdu : tout reste lisible, et un projet se désarchive en un clic.",
    sections: [
      {
        title: "Désarchiver",
        points: ["Ouvre le projet, puis « Désarchiver » dans son en-tête. Il revient dans la liste des projets."],
      },
    ],
    tour: [step(PAGE_TITLE, "Les projets terminés", "Ouvre un projet pour le relire ou le désarchiver.")],
  },
  {
    id: "project-home",
    title: "La page d'un projet",
    matches: [path("")],
    intro: "L'accueil d'un projet : ses outils, ses personnes, et tout ce qui s'y passe.",
    sections: [
      {
        title: "Les outils",
        points: [
          "Chaque carte est un outil : tâches, messages, documents, tableau de cartes, chat, rétrospective, reporting…",
          "« Ajouter un outil » en ajoute un ; les réglages du projet règlent lesquels sont en onglets.",
        ],
      },
      {
        title: "Les personnes",
        points: [
          "« Inviter des personnes » ajoute quelqu'un au projet. Un projet ouvert est accessible à tout le hub.",
          "L'étoile met le projet en favori. Le menu ··· copie le lien, enregistre comme modèle, ou te fait quitter le projet.",
        ],
      },
    ],
    tour: [
      step(PAGE_TITLE, "Le projet", "Son nom ; l'étoile à côté le met en favori."),
      step(['[data-testid="perma-toolbar"]'], "Qui y a accès", "Les personnes du projet, l'invitation, le chat et l'ajout d'un outil."),
      step(['[data-testid="project-invite"]'], "Inviter", "Ajoute des personnes du hub, ou invite quelqu'un par e-mail."),
      step(['[data-testid="add-tool-trigger"]'], "Ajouter un outil", "Tâches, messages, documents, tableau de cartes, rétrospective…"),
      step(PROJECT_TABS, "Les onglets", "Les outils du projet, à portée d'un clic sur toutes ses pages."),
      step(['[data-testid="grille-outils"]', "main section:has(> #t-outils)"], "Les outils", "Chaque carte ouvre un outil et montre ce qui y est récent."),
      step(['[data-testid="project-gestes"]'], "Plus d'actions", "Copier le lien, enregistrer comme modèle, quitter le projet."),
    ],
  },
  {
    id: "project-people",
    title: "Les personnes du projet",
    matches: [path("/personnes")],
    intro: "Qui fait partie du projet, comment ils et elles y sont arrivé·es, et ce qui te notifie, toi.",
    sections: [
      {
        title: "Gérer",
        points: [
          "Ajoute des personnes du hub, ou invite quelqu'un par e-mail.",
          "Les groupes permettent d'adresser une notification ou une tâche à plusieurs personnes d'un coup.",
          "Tes notifications : choisis d'être prévenu·e de tout, des mentions seulement, ou de rien.",
        ],
      },
    ],
    tour: [
      step(['[data-testid="acces-du-projet"]'], "L'accès", "Sur invitation, ou ouvert à tout le hub."),
      step(["main section:has(> #mes-notifications-titre)"], "Tes notifications", "Ce que ce projet t'envoie."),
      step(["main form"], "Ajouter des personnes", "Choisis dans le hub, ou invite par e-mail."),
      step(['[data-testid="groupes-du-projet"]'], "Les groupes", "Des personnes réunies sous un nom, pour les notifier ensemble."),
    ],
  },
  {
    id: "project-settings",
    title: "Les réglages du projet",
    matches: [path("/reglages"), path("/reglages/outils/\\d+")],
    intro: "Le nom, l'image, l'accès et les outils du projet, et de quoi l'archiver ou le jeter.",
    sections: [
      {
        title: "Ce qui se règle",
        points: [
          "Nom, description, dates et image du projet.",
          "Les onglets : renomme un outil, masque ceux dont l'équipe ne se sert pas.",
          "Archiver met le projet de côté ; le jeter l'envoie à la corbeille du hub pendant 30 jours.",
        ],
      },
    ],
    tour: [
      step(["main form"], "Nom et description", "Ce que tout le monde voit en ouvrant le projet."),
      step(['[data-testid="project-icon-setting"]'], "L'image", "Une image ou une couleur, pour reconnaître le projet d'un coup d'œil."),
      step(['[data-testid="outils-hors-onglets"]', '[data-testid="tool-settings-form"]'], "Les outils", "Renomme, masque ou ajoute un outil."),
    ],
  },
  {
    id: "project-trash",
    title: "La corbeille et les archives du projet",
    matches: [path("/corbeille"), path("/elements-archives")],
    intro: "Ce qui a été jeté ou archivé dans le projet. Un élément jeté y reste 30 jours avant de disparaître.",
    sections: [
      {
        title: "Récupérer",
        points: ["« Restaurer » remet l'élément à sa place, avec ses commentaires.", "Un élément archivé se désarchive depuis sa propre page."],
      },
    ],
    tour: [step(PAGE_TITLE, "Les éléments", "Ouvre un élément pour le relire, ou restaure-le.")],
  },
  {
    id: "project-tasks",
    title: "Les tâches du projet",
    matches: [path("/taches")],
    intro: "Les listes de tâches du projet. Chaque liste rassemble les tâches d'un même sujet.",
    sections: [
      {
        title: "Travailler",
        points: [
          "Ajoute une tâche en bas d'une liste ; assigne-la et donne-lui une échéance.",
          "Glisse une tâche pour la changer d'ordre ou de liste.",
          "Coche une tâche pour la terminer : elle rejoint les accomplies.",
        ],
      },
      {
        title: "Organiser",
        points: [
          "Coche plusieurs tâches pour les déplacer, les assigner ou les terminer d'un coup.",
          "Un modèle de liste recrée en un clic des tâches que tu refais souvent.",
        ],
      },
    ],
    tour: [
      step(PROJECT_TABS, "Les onglets du projet", "Les autres outils du projet."),
      step(['main section[aria-labelledby^="liste-"]', "main section"], "Une liste", "Ses tâches ; ouvre le titre pour la liste complète, avec ses commentaires."),
      step(['main button[aria-label^="Actions de la liste"]'], "Les gestes d'une liste", "Renommer, déplacer, archiver la liste, ou l'enregistrer comme modèle."),
      step(['main input[aria-label^="Sélectionner « "]'], "Plusieurs à la fois", "Coche des tâches pour les déplacer, les assigner ou les terminer d'un coup."),
      step(['main button[aria-label="Ajouter une tâche dans les tâches libres"]'], "Une tâche sans liste", "Ajoute une tâche libre, rangée plus tard si besoin."),
      step(['main [data-help="tasks-new-list"]', ...PAGE_ACTIONS], "Nouvelle liste", "Commence une liste pour un nouveau sujet, ou pars d'un modèle."),
    ],
  },
  {
    id: "project-todolist",
    title: "Une liste de tâches",
    matches: [path("/todolists/\\d+")],
    intro: "Une liste et ses tâches, avec sa discussion en dessous.",
    sections: [
      {
        title: "Les tâches",
        points: [
          "Ajoute une tâche, assigne-la, donne-lui une échéance. Glisse pour changer l'ordre.",
          "Les accomplies se replient en bas de liste.",
        ],
      },
      {
        title: "La discussion",
        points: ["« Suivre cette liste » te prévient de chaque nouvelle tâche ou commentaire."],
      },
    ],
    tour: [
      step(PAGE_TITLE, "La liste", "Son nom et sa description."),
      step(['main section[aria-label="Tâches de la liste"]'], "Les tâches", "Coche pour terminer, clique pour ouvrir le détail."),
      step(ITEM_GESTURES, "Les gestes", "Déplacer, archiver, copier le lien de la liste."),
      step(COMMENTS, "Les commentaires", "Discute de la liste ; mentionne quelqu'un avec @."),
    ],
  },
  {
    id: "project-todo",
    title: "Une tâche",
    matches: [path("/todos/\\d+")],
    intro: "Le détail d'une tâche : qui s'en occupe, pour quand, ses sous-tâches et sa discussion.",
    sections: [
      {
        title: "Préciser",
        points: [
          "Assigne une ou plusieurs personnes, donne une échéance, ajoute des notes.",
          "« Répéter » la recrée à intervalle régulier.",
          "Les sous-tâches découpent un travail en étapes.",
        ],
      },
      {
        title: "Suivre",
        points: ["Les commentaires notifient les personnes assignées et celles qui suivent la tâche."],
      },
    ],
    tour: [
      step(['main section[aria-label="Gestes sur la tâche"]'], "Les gestes", "Terminer, assigner, donner une échéance, déplacer."),
      step(PAGE_TITLE, "La tâche", "Son intitulé et ses notes."),
      step(['[data-testid="todo-repeat-current"]'], "Répéter", "Une tâche qui revient se recrée toute seule."),
      step(["main section:has(> #t-subtasks)"], "Les sous-tâches", "Découpe le travail en étapes à cocher."),
      step(COMMENTS, "La discussion", "Commente, joins un fichier, mentionne avec @."),
    ],
  },
  {
    id: "project-task-templates",
    title: "Les modèles de listes",
    matches: [path("/taches/modeles")],
    intro: "Un modèle de liste garde des tâches que tu refais souvent, pour les recréer en un clic dans n'importe quel projet.",
    sections: [
      {
        title: "Utiliser",
        points: ["Enregistre une liste existante comme modèle depuis son menu, puis recrée-la ici quand il le faut."],
      },
    ],
    tour: [step(PAGE_TITLE, "Les modèles", "Choisis un modèle pour en faire une nouvelle liste dans ce projet.")],
  },
  {
    id: "project-messages",
    title: "Les messages du projet",
    matches: [path("/messages")],
    intro: "Le tableau de messages du projet : annonces, comptes rendus, propositions. Ils restent, à l'inverse du chat.",
    sections: [
      {
        title: "Lire et écrire",
        points: [
          "Un message non lu est signalé. Ouvre-le pour le lire et le commenter.",
          "« Nouveau message » : titre, catégorie et texte ; choisis qui est notifié.",
          "Déplace un message vers un autre projet si besoin.",
        ],
      },
    ],
    tour: [
      step(PAGE_ACTIONS, "Nouveau message", "Écris à l'équipe du projet."),
      step(PROJECT_TABS, "Les onglets", "Les autres outils du projet."),
      step(['main section[aria-labelledby="t-messages"]', "main ul"], "Les messages", "Les plus récents en haut ; les non lus sont signalés."),
    ],
  },
  {
    id: "project-documents",
    title: "Docs et fichiers du projet",
    matches: [path("/documents"), path("/documents/\\d+")],
    intro: "Les documents, fichiers, liens et dossiers du projet, rangés comme tu veux.",
    sections: [
      {
        title: "Ajouter",
        points: [
          "« Nouveau » crée un document, envoie des fichiers, ajoute un lien (Google Drive, Dropbox…) ou un dossier.",
          "Glisse des fichiers depuis ton ordinateur directement dans la liste.",
        ],
      },
      {
        title: "Ranger",
        points: [
          "« Sélectionner » coche plusieurs éléments pour les déplacer, les archiver ou les jeter.",
          "Un élément peut aussi rejoindre la Bibliothèque du collectif.",
        ],
      },
    ],
    tour: [
      step(PROJECT_TABS, "Les onglets", "Les autres outils du projet."),
      step(['main section[aria-labelledby="t-dossier"]'], "Le dossier", "Son contenu ; « Nouveau » pour ajouter un document, un fichier, un lien ou un dossier."),
      step(['[data-testid="depot-liste"]'], "Les éléments", "Ouvre un élément, ou glisse ici des fichiers depuis ton ordinateur."),
    ],
  },
  {
    id: "project-document-new",
    title: "Ajouter aux documents",
    matches: [path("/documents/nouveau"), path("/documents/document/\\d+/modifier"), path("/documents/fichiers/nouveau"), path("/documents/liens/nouveau"), path("/documents/dossiers/nouveau"), path("/documents/dossier/\\d+/modifier")],
    intro: "Un document s'écrit ici ; un fichier s'envoie depuis ton ordinateur ; un lien pointe vers un service en ligne ; un dossier range le reste.",
    sections: [
      {
        title: "Bon à savoir",
        points: [
          "Un document se met en forme, accueille des images, et peut démarrer par une note vocale.",
          "Plusieurs fichiers s'envoient d'un coup.",
          "Choisis qui est notifié de l'ajout.",
        ],
      },
    ],
    tour: [
      step(BREADCRUMB, "Où ça va", "Le fil d'Ariane dit le dossier où l'élément sera rangé."),
      step(["main form"], "Le contenu", "Titre et contenu, fichiers ou lien selon ce que tu ajoutes."),
      step(['main form button[type="submit"]'], "Enregistrer", "L'élément rejoint le dossier ; les personnes choisies sont notifiées."),
    ],
  },
  {
    id: "project-document",
    title: "Un document, un fichier ou un lien",
    matches: [path("/documents/document/\\d+"), path("/documents/fichier/\\d+"), path("/documents/lien/\\d+"), path("/inboxes/\\d+"), path("/forwards/\\d+")],
    intro: "Un élément des documents du projet, avec sa discussion.",
    sections: [
      {
        title: "Ce que tu peux faire",
        points: [
          "Le modifier, le déplacer, le copier dans un autre projet ou le ranger dans la Bibliothèque.",
          "Commenter en bas ; les personnes qui suivent sont notifiées.",
          "Un fichier garde ses versions : envoie-en une nouvelle sans perdre l'ancienne.",
        ],
      },
    ],
    tour: [
      step(PAGE_TITLE, "L'élément", "Son titre, et son contenu juste en dessous."),
      step(ITEM_GESTURES, "Les gestes", "Modifier, déplacer, archiver, copier le lien."),
      step(['[data-testid="notified"]'], "Qui a été prévenu", "Les personnes notifiées de cet élément."),
      step(COMMENTS, "La discussion", "Commente, mentionne avec @."),
    ],
  },
  {
    id: "project-card-table",
    title: "Le tableau de cartes",
    matches: [path("/tableaux/\\d+"), path("/colonnes/\\d+")],
    intro: "Un tableau en colonnes, comme un kanban : chaque carte avance d'une colonne à l'autre au fil du travail.",
    sections: [
      {
        title: "Les cartes",
        points: [
          "Ajoute une carte dans une colonne ; glisse-la vers la suivante quand elle avance.",
          "« En attente » garde les cartes pas encore triées ; « Fait » celles terminées.",
          "Une carte a sa personne assignée, son échéance, ses étapes et sa discussion.",
        ],
      },
      {
        title: "Les colonnes",
        points: ["Ajoute, renomme, colore ou replie une colonne. Une colonne peut avoir ses propres abonné·es."],
      },
    ],
    tour: [
      step(['[data-testid="zone-attente"]'], "En attente", "Les cartes pas encore triées."),
      step(['[data-testid="colonnes-de-travail"]', '[data-testid="zone-actives"]'], "Les colonnes", "Glisse une carte d'une colonne à l'autre quand elle avance."),
      step(['[data-testid="colonnes-archivees"]'], "Les colonnes archivées", "Celles qu'on a mises de côté."),
      step(['main [aria-label="Discussion de la colonne"]'], "La discussion de la colonne", "Échange sur les cartes de cette colonne."),
    ],
  },
  {
    id: "project-card",
    title: "Une carte",
    matches: [path("/cartes/\\d+"), path("/tableaux/\\d+/cartes/nouvelle")],
    intro: "Une carte du tableau : son contenu, qui s'en charge, son échéance et ses étapes.",
    sections: [
      {
        title: "Faire avancer",
        points: [
          "Change sa colonne pour la faire avancer.",
          "Les étapes découpent la carte ; chacune peut être assignée.",
          "Commente en bas pour en discuter.",
        ],
      },
    ],
    tour: [
      step(PAGE_TITLE, "La carte", "Son titre et ses notes."),
      step(ITEM_GESTURES, "Les gestes", "Déplacer, archiver, copier le lien."),
      step(COMMENTS, "La discussion", "Commente, mentionne avec @."),
    ],
  },
  {
    id: "project-retrospectives",
    title: "Les rétrospectives",
    matches: [path("/retrospectives"), path("/retrospectives/new")],
    intro: "Une rétrospective fait le point en équipe : ce qui a marché, ce qui a coincé, ce qu'on change.",
    sections: [
      {
        title: "Lancer",
        points: ["Crée une rétrospective, puis faites-la ensemble, étape par étape. Les décisions deviennent des tâches."],
      },
    ],
    tour: [
      step(['[data-testid="retro-new-form"]', ...PAGE_ACTIONS], "Nouvelle rétrospective", "Donne-lui un nom et commence."),
      step(['[data-testid="retro-list"]'], "Les précédentes", "Relis ce qui a été dit et décidé."),
    ],
  },
  {
    id: "project-retrospective",
    title: "Une rétrospective",
    matches: [path("/retrospectives/\\d+")],
    intro: "La rétrospective se fait en étapes : on regarde en arrière, on en tire des leçons, puis on décide.",
    sections: [
      {
        title: "Avancer",
        points: [
          "Chaque étape a sa feuille ; tout le monde peut écrire en même temps.",
          "Les tâches décidées à la fin rejoignent les listes du projet.",
        ],
      },
    ],
    tour: [
      step(['[data-testid="retro-steps"]'], "Les étapes", "Où vous en êtes, et ce qui reste à faire."),
      step(['[data-testid="retro-sheet"]'], "La feuille", "Écrivez ensemble ; tout s'enregistre au fil de l'eau."),
      step(['[data-testid="retro-pager"]'], "Avancer", "Passe à l'étape suivante quand tout le monde a fini."),
    ],
  },
  {
    id: "project-reporting",
    title: "Le reporting du projet",
    matches: [path("/reporting")],
    intro: "Le temps et l'argent du projet : heures déclarées, devis, facturé, encaissé, dépenses.",
    sections: [
      {
        title: "Lire",
        points: [
          "Les heures viennent des timesheets de l'équipe.",
          "Pour un projet Design, le devis accepté se compare au facturé et à l'encaissé.",
          "Ce que les prestations laissent à l'équipe = facturé moins les dépenses ventilées sur le projet.",
        ],
      },
    ],
    tour: [
      step(['main section[aria-labelledby="reporting-heures"]'], "Les heures", "Le total des heures déclarées sur le projet."),
      step(['[data-testid="reporting-design-money"]'], "L'argent", "Devis, facturé, encaissé et dépenses."),
      step(['[data-testid="reporting-design-time"]', 'main section[aria-labelledby="reporting-temps"]'], "Le temps passé", "Par personne et par période."),
    ],
  },
];
