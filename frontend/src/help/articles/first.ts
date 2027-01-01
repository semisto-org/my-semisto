import type { HelpArticle } from "../types";

export const FIRST_ARTICLES: HelpArticle[] = [
  {
    id: "meeting",
    title: "Une réunion",
    matches: [/^\/meetings\/\d+\/?$/, /^\/events\/\d+\/?$/],
    intro:
      "La page d'une réunion la suit d'un bout à l'autre : on la prépare, on la tient, puis on garde ce qui s'est dit et décidé. Ce que tu vois dépend du moment : avant, pendant ou après.",
    sections: [
      {
        title: "Avant",
        points: [
          "Construis l'ordre du jour : ajoute des points, donne à chacun une durée et la personne qui le porte, change leur ordre en les glissant.",
          "Chaque participant·e peut proposer un point. L'organisation l'accepte, ou le refuse avec un mot d'explication.",
          "Le cadre de droite donne la date, le lieu, le lien visio et les personnes invitées.",
        ],
      },
      {
        title: "Pendant",
        points: [
          "« Démarrer la réunion » ouvre la vue réunion, en plein écran : le point en cours, son chrono, les notes et ce qu'on en décide.",
          "« Traité » passe au point suivant. Les tâches décidées arrivent tout de suite chez les personnes à qui elles sont assignées.",
          "Tu peux quitter la vue réunion pour la page complète, et y revenir quand tu veux.",
        ],
      },
      {
        title: "Après",
        points: [
          "Le compte rendu s'écrit ici, à la main ou en le demandant à Nova, puis se partage avec les participant·es.",
          "Les tâches, les notes de séance, les heures et le transcript restent rangés sous des plis, avec leur résumé.",
          "Les flèches de l'en-tête mènent à l'édition précédente ou suivante de la même réunion.",
        ],
      },
    ],
    tour: [
      {
        target: ['[data-testid="meeting-header"]'],
        title: "La réunion en un coup d'œil",
        text: "Le titre, la date, le lieu et le nombre d'invité·es. Une pastille dit si elle approche, si elle est en cours ou terminée.",
      },
      {
        target: ['[data-testid="meeting-editions"]'],
        title: "Les autres éditions",
        text: "Une réunion qui revient (chaque lundi, chaque mois) se suit d'une édition à l'autre avec ces flèches.",
      },
      {
        target: ['[data-testid="meeting-start-primary"]', '[data-testid="meeting-end-primary"]', '[data-focus="meeting-organisation"]'],
        title: "Les gestes de l'organisation",
        text: "Démarrer, terminer, modifier, déplacer ou annuler la réunion. Le menu « ··· » garde les gestes plus rares.",
      },
      {
        target: ['[data-testid="agenda-section"]', '[data-testid="meeting-fold-agenda"]'],
        title: "L'ordre du jour",
        text: "Les points à traiter, avec leur durée et la personne qui les porte. Le total te dit si la réunion tient dans le temps prévu.",
      },
      {
        target: ['[data-testid="meeting-proposals"]'],
        title: "Les propositions",
        text: "Un point proposé par un·e participant·e attend ici que l'organisation l'accepte. Les autres peuvent le soutenir d'un pouce.",
      },
      {
        target: ['[data-testid="meeting-infos"]'],
        title: "Les infos pratiques",
        text: "Qui organise, qui est invité, où et quand. Le lien visio et l'événement Google Agenda sont là aussi.",
      },
      {
        target: ['[data-testid="meeting-minutes-card"]', '[data-testid="event-minutes"]'],
        title: "Le compte rendu",
        text: "Écris-le ou demande-le à Nova à partir des notes et du transcript, puis partage-le.",
      },
      {
        target: ['[data-testid="meeting-tasks-card"]'],
        title: "Les tâches décidées",
        text: "Chaque tâche a ses personnes et son échéance. Elle se range ensuite dans la liste d'une activité Academy ou dans les tâches du collectif.",
      },
      {
        target: ['[data-testid="meeting-folds"]', '[data-testid="meeting-notes-card"]'],
        title: "Le reste de la réunion",
        text: "Les notes de séance, les heures à pointer et le transcript. Sur une réunion terminée, chaque pli montre son résumé avant de s'ouvrir.",
      },
      {
        target: ['[data-testid="meeting-thread"]'],
        title: "La discussion",
        text: "Un mot avant ou après la réunion se laisse ici, sous la page, et prévient les personnes qui la suivent.",
      },
    ],
  },
  {
    id: "academy-session",
    title: "Une session Academy",
    matches: [/^\/academy\/sessions\/\d+(\/.*)?$/, /^\/projects\/\d+\/participants\/\d+$/],
    intro:
      "Une session, c'est une édition d'une activité : ses dates, ses inscrit·es, ses paiements et tout ce qu'il faut préparer. Les onglets découpent le travail, du premier message au bilan.",
    sections: [
      {
        title: "Les onglets",
        points: [
          "Vue d'ensemble : ce qu'il reste à faire pour l'étape en cours, les prochaines séances et les infos pratiques, modifiables sur place.",
          "Participant·es : les inscriptions et les paiements, les présences, les emails et les retours.",
          "Programme : le déroulé, jour par jour, et les documents.",
          "Organisation : les tâches et le workflow.",
          "Argent : le budget prévu, puis le bilan.",
        ],
      },
      {
        title: "Les inscriptions",
        points: [
          "La Vue d'ensemble montre les places prises et l'argent encaissé sur ce qui est attendu.",
          "Les inscriptions en ligne arrivent toutes seules par le formulaire public. « Inscrire quelqu'un » en ajoute une à la main.",
          "Clique sur une personne pour ouvrir sa fiche : paiement, échéancier, relance ou annulation.",
          "« À traiter » rassemble les inscriptions sans nouvelles depuis trop longtemps.",
        ],
      },
      {
        title: "Le jour même",
        points: ["Le jour d'une séance, un bouton ouvre le Jour J : ce qu'il faut sous la main pour accueillir le groupe."],
      },
    ],
    tour: [
      {
        target: ['[data-testid="session-entete"]', '[data-testid="outil-entete"]'],
        title: "La session",
        text: "Son nom, ses dates, son lieu, ses animateur·rices, et l'étape où elle en est, de la préparation à la clôture.",
      },
      {
        target: ['[data-help="session-tabs"]'],
        title: "Les onglets",
        text: "Cinq onglets, dans l'ordre du travail. Quand un onglet tient plusieurs pages, elles se choisissent juste en dessous.",
      },
      {
        target: ['[data-testid="gauge-seats"]', '[data-testid="jauges"]', '[data-testid="prix"]'],
        title: "Les jauges",
        text: "Les places prises sur la capacité, et l'argent encaissé sur ce qui est attendu.",
      },
      {
        target: ['[data-help="session-registrants"]'],
        title: "Les inscrit·es",
        text: "Une ligne par inscription. L'icône dit comment la personne paie, sa couleur où en est l'argent : vert payé, jaune incomplet, rose en retard. Les filtres montrent ce qui attend un geste, et « ··· » tout le reste.",
      },
      {
        target: ["#bouton-inscrire"],
        title: "Inscrire à la main",
        text: "Pour une inscription reçue par téléphone ou sur place. Celles du formulaire en ligne arrivent toutes seules.",
      },
      {
        target: ['[data-testid="inscription-publique"]'],
        title: "Le formulaire public",
        text: "Le lien à partager pour s'inscrire en ligne, et s'il est ouvert ou fermé.",
      },
      {
        target: ['[data-help="session-to-process"]'],
        title: "À traiter",
        text: "Ces inscriptions n'ont rien donné depuis plusieurs jours : une dernière relance, ou l'annulation, depuis « ··· ».",
      },
      {
        target: ['[data-testid="emails-auto"]'],
        title: "Les e-mails automatiques",
        text: "Ce que la session envoie toute seule aux inscrit·es (confirmation, rappel, remerciement) et quand.",
      },
    ],
  },
  {
    id: "collective-tasks",
    title: "Les tâches du collectif",
    matches: [/^\/tasks(\/.*)?$/],
    intro:
      "Ici vivent les listes de tâches du collectif, et celles des activités Academy. Chaque membre actif peut lire les listes du collectif, en créer et s'y assigner. Ce qui t'est assigné, ici ou ailleurs, se retrouve aussi dans « Mes tâches ».",
    sections: [
      {
        title: "Les activités Academy",
        points: [
          "Chaque activité a une seule liste de tâches, créée avec elle. Sa carte mène à cette liste, sur la page de l'activité.",
          "Tu ne vois que les activités auxquelles tu as accès.",
        ],
      },
      {
        title: "Les mini-projets",
        points: [
          "Un mini-projet est une liste avec un objectif, une personne responsable et une date de fin : un événement, un chantier.",
          "Ses tâches se rangent en étapes. L'étape en cours est ouverte, les autres se déplient d'un clic.",
          "La discussion et les fichiers sont à côté des tâches. « ··· » permet de le modifier ou de le repasser en liste simple.",
        ],
      },
      {
        title: "Les listes en continu",
        points: [
          "C'est le travail courant, sans date de fin. Chaque carte donne le nombre de tâches à faire et la prochaine.",
          "Ouvre une carte pour ajouter des tâches, les assigner, leur donner une échéance et les cocher.",
          "Glisse une carte par sa poignée pour changer l'ordre. Dans « ··· », une liste peut devenir un mini-projet.",
        ],
      },
      {
        title: "Réserver une liste à un groupe",
        points: [
          "Dans « ··· », « Choisir qui y a accès » réserve la liste à un ou plusieurs groupes, par exemple le CA. Un cadenas le rappelle sur sa carte.",
          "Les autres ne voient ni la liste, ni ses tâches, ni sa discussion, nulle part dans My Semisto.",
        ],
      },
      {
        title: "Trier ce que tu vois",
        points: ["« Les miennes » ne garde que les listes où tu as quelque chose à faire, « Avec échéance » celles qui ont une date."],
      },
      {
        title: "Créer",
        points: [
          "« Nouvelle liste » demande d'abord la sorte : en continu, ou mini-projet.",
          "Une liste entièrement faite se replie toute seule. Tu peux la réafficher sous les cartes.",
        ],
      },
    ],
    tour: [
      {
        target: ['[data-help="tasks-summary"]'],
        title: "Où on en est",
        text: "Le nombre de listes, de tâches à faire et de tâches en retard dans tout le collectif.",
      },
      {
        target: ['[data-help="tasks-filters"]'],
        title: "Trier",
        text: "« Les miennes » pour ne voir que ce qui te concerne, « Avec échéance » pour ce qui a une date.",
      },
      {
        target: ["[data-card-list]"],
        title: "Une liste",
        text: "Ce qui reste à faire et la prochaine tâche. Clique dessus pour l'ouvrir et travailler dedans.",
      },
      {
        target: ["[data-card-list] [id^='poignee-liste-']"],
        title: "Changer l'ordre",
        text: "Saisis la poignée pour glisser la carte ailleurs. Au clavier, les flèches font la même chose.",
      },
      {
        target: ['[data-help="tasks-new-list"]', 'main [data-help="page-actions"]'],
        title: "Une nouvelle liste",
        text: "Pour un nouveau sujet : du travail courant, ou un mini-projet avec un objectif et une fin.",
      },
    ],
  },
  {
    id: "library",
    title: "La Bibliothèque",
    matches: [/^\/library\/?$/, /^\/library\/folders\/\d+\/?$/],
    intro:
      "La Bibliothèque garde les documents du collectif qui n'appartiennent à aucun projet : modèles, chartes, comptes rendus, photos. Elle se range en dossiers, comme sur un ordinateur.",
    sections: [
      {
        title: "Ranger",
        points: [
          "L'arbre de gauche montre tous les dossiers. Clique sur un dossier pour l'ouvrir.",
          "Glisse des fichiers depuis ton ordinateur sur la page pour les envoyer dans le dossier ouvert, ou sur un dossier pour les y mettre.",
          "« Nouveau » crée un dossier, un document à écrire ici, ou un lien vers Google Drive.",
        ],
      },
      {
        title: "Retrouver",
        points: [
          "La recherche fouille le dossier ouvert et ses sous-dossiers, ou toute la Bibliothèque depuis son accueil.",
          "Trie par nom, par date (Récents) ou par taille.",
        ],
      },
      {
        title: "Plusieurs à la fois",
        points: ["Coche des éléments pour les déplacer, les télécharger d'un coup (zip) ou les mettre à la corbeille. Un élément jeté se restaure depuis la corbeille pendant 30 jours."],
      },
      {
        title: "Qui y a accès",
        points: ["Un dossier peut être réservé à certains groupes. Un cadenas le signale dans l'arbre, et le cadre « Accès au dossier » permet de le régler."],
      },
    ],
    tour: [
      {
        target: ['main [data-help="page-actions"]'],
        title: "Ajouter",
        text: "Envoie des fichiers depuis ton ordinateur, ou crée un dossier, un document ou un lien Google Drive.",
      },
      {
        target: ['[data-help="library-tree"]'],
        title: "Les dossiers",
        text: "Tout l'arbre de la Bibliothèque. La corbeille est en bas, avec ce qui y attend.",
      },
      {
        target: ['[data-help="library-access"]'],
        title: "L'accès au dossier",
        text: "Ouvert à tout le collectif, ou réservé à des groupes. Les sous-dossiers suivent la même règle.",
      },
      {
        target: ['[data-help="library-search"]'],
        title: "Chercher et trier",
        text: "Tape un bout de nom pour trouver un élément, ici et dans les sous-dossiers. Les boutons à côté changent l'ordre.",
      },
      {
        target: ['[data-help="library-folders"]'],
        title: "Les sous-dossiers",
        text: "Clique pour entrer. Glisse un fichier sur un dossier pour l'y ranger.",
      },
      {
        target: ['[data-help="library-files"]', '[data-help="library-drop-zone"]'],
        title: "Les fichiers",
        text: "Clique sur un fichier pour l'ouvrir. Coche-en plusieurs pour les déplacer, les télécharger ou les jeter d'un coup.",
      },
    ],
  },
];
