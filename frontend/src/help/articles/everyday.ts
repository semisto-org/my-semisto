// Everyday screens: home, my tasks, agenda, events, meeting types, the
// collective's messages, the chat, notifications and hubs.
import { BREADCRUMB, PAGE_ACTIONS, PAGE_TITLE, step, type HelpArticle } from "../types";

export const EVERYDAY_ARTICLES: HelpArticle[] = [
  {
    id: "home",
    title: "L'accueil",
    matches: [/^\/$/],
    intro: "L'accueil te dit en un regard ce qui se passe chez Semisto cette semaine et ce qui t'attend, toi.",
    sections: [
      {
        title: "Ce que tu y trouves",
        points: [
          "Ta prochaine réunion du jour, avec le bouton pour la rejoindre dès une heure avant.",
          "« À faire aujourd'hui » : cinq tâches au plus (en retard, du jour, puis celles que tu suis), à cocher sur place.",
          "« On t'attend » : ce que quelqu'un t'a demandé et que tu n'as pas encore ouvert.",
          "« La semaine chez Semisto » : les événements du collectif, du lundi au dimanche.",
          "Les nouvelles du mois et les personnes à contacter dans le hub.",
        ],
      },
      {
        title: "Aller plus loin",
        points: [
          "Un clic sur un événement ouvre sa page, avec son ordre du jour et son lien visio.",
          "Les blocs changent selon ton rôle : une personne membre ne voit pas les mêmes que l'équipe.",
        ],
      },
    ],
    tour: [
      step(PAGE_TITLE, "Bonjour", "L'accueil s'ouvre sur toi. Il change selon le moment de la journée et ton rôle dans le hub."),
      step(['[data-testid="home-next-meeting"]'], "Ta prochaine réunion", "La réunion du jour qui vient, ou celle qui a commencé : rejoins la visio ou ouvre l'ordre du jour."),
      step(['[data-testid="home-today-tasks"]'], "À faire aujourd'hui", "Coche une tâche sans quitter la page. Un deuxième clic la rouvre."),
      step(['[data-testid="home-waiting"]'], "On t'attend", "Une mention, une tâche confiée, un email à relire : ouvre la ligne et elle disparaît d'ici."),
      step(['[data-testid="home-week"]'], "La semaine chez Semisto", "Les événements du collectif. Clique sur l'un d'eux pour l'ouvrir."),
      step(['[data-testid="accueil-hub-admins-1"]', '[data-testid^="accueil-hub-admins"]'], "À qui t'adresser", "Les admins du hub, à contacter pour un accès, un réglage ou une question."),
    ],
  },
  {
    id: "my-tasks",
    title: "Mes tâches",
    matches: [/^\/my\/tasks$/],
    intro: "Toutes les tâches qui te sont assignées, tous projets confondus, avec tes rappels personnels.",
    sections: [
      {
        title: "Organiser ta journée",
        points: [
          "Les tâches sont rangées par échéance : en retard, aujourd'hui, bientôt, puis sans date.",
          "Coche une tâche pour la marquer faite. L'étoile la met dans « Ma journée ».",
          "Le menu ⋯ d'une ligne la déplace, change son échéance ou l'ouvre dans son projet.",
        ],
      },
      {
        title: "Tes rappels",
        points: [
          "Les rappels sont des post-its à toi seul·e, sans projet : une idée, un coup de fil à passer.",
          "« Nouvelle tâche » crée une vraie tâche, dans le projet et la liste de ton choix.",
        ],
      },
      {
        title: "Ne rien oublier",
        points: ["Active le récapitulatif du lundi pour recevoir tes tâches de la semaine par e-mail."],
      },
    ],
    tour: [
      step(PAGE_ACTIONS, "Nouvelle tâche", "Crée une tâche dans le projet et la liste de ton choix, assignée à toi ou à quelqu'un d'autre."),
      step(["#filtre-texte", 'main input[aria-label="Filtrer"]'], "Filtrer", "Tape quelques lettres pour ne garder que les tâches qui en parlent, ou choisis un projet."),
      step(['[data-testid="post-its"]'], "Tes rappels", "Des post-its à toi seul·e. Clique sur l'un d'eux pour l'ouvrir, le compléter ou le transformer en tâche."),
      step(['main section[aria-label="Ma journée"]'], "Tes tâches", "Rangées par échéance. Coche pour terminer, le menu ⋯ pour déplacer ou replanifier."),
      step(['[data-testid="weekly-tasks-toggle"]'], "Le récapitulatif du lundi", "Reçois tes tâches de la semaine par e-mail, chaque lundi matin."),
    ],
  },
  {
    id: "agenda",
    title: "L'agenda",
    matches: [/^\/agenda$/],
    intro: "L'agenda du collectif : réunions, activités, événements et, si tu le veux, les échéances de tes tâches.",
    sections: [
      {
        title: "Naviguer",
        points: [
          "Passe de la semaine au mois ou à l'année, et avance ou recule d'une période avec les flèches.",
          "« Afficher » choisit entre les événements, les tâches, ou les deux.",
          "Un clic sur un événement l'ouvre dans un panneau, sans quitter l'agenda.",
        ],
      },
      {
        title: "Ajouter",
        points: [
          "« Nouvel événement » ouvre un formulaire court : titre, date, lieu, participant·es. Coche « réunion » pour lui donner un ordre du jour.",
          "Clique sur un jour vide pour y créer un événement directement.",
        ],
      },
      {
        title: "Dans ton propre agenda",
        points: ["Abonne ton agenda Google, Apple ou Outlook pour voir les événements de Semisto à côté des tiens."],
      },
    ],
    tour: [
      step(PAGE_TITLE, "La période affichée", "Le titre dit la semaine, le mois ou l'année que tu regardes."),
      step(['main [aria-label="Vue"]'], "Semaine, mois ou année", "Change de vue selon ce que tu cherches : le détail des jours ou le paysage de la saison."),
      step(['main [role="group"][aria-label="Période"]'], "Avancer, reculer", "Les flèches changent de période ; « Cette semaine » ou « Ce mois-ci » te ramène à aujourd'hui."),
      step(['main [aria-label="Afficher"]'], "Événements et tâches", "Montre seulement les événements, seulement les tâches à échéance, ou les deux."),
      step(['[data-testid="agenda-grille-semaine"]', '[data-testid="agenda-grille"]', '[data-help="agenda-days"]'], "La grille", "Clique sur un événement pour l'ouvrir, ou sur un jour vide pour en créer un."),
      step(PAGE_ACTIONS, "Ajouter un événement", "« Nouvel événement » ouvre le formulaire. « Types de réunions » rassemble les réunions qui reviennent."),
      step(['[data-testid="agenda-abonnement"]'], "Dans ton agenda", "Abonne ton agenda personnel pour y voir les événements de Semisto."),
    ],
  },
  {
    id: "meeting-types",
    title: "Les types de réunions",
    matches: [/^\/meetings$/, /^\/meetings\/types\/\d+$/],
    intro: "Un type de réunion rassemble toutes les éditions d'une réunion qui revient : le cercle du lundi, la réunion d'équipe du mois.",
    sections: [
      {
        title: "À quoi ça sert",
        points: [
          "Retrouver toutes les éditions passées et à venir d'une même réunion, avec leurs comptes rendus.",
          "Suivre les tâches décidées d'une fois à l'autre : à l'ouverture d'une réunion, toutes celles qui sont encore ouvertes se trient en un geste (faite, garder, confier, abandonner).",
          "Préparer la prochaine édition en partant de la précédente.",
        ],
      },
    ],
    tour: [
      step(PAGE_TITLE, "Les réunions qui reviennent", "Chaque type rassemble les éditions d'une même réunion."),
      step(['main ul', "main ol"], "Les éditions", "Ouvre une édition pour lire son compte rendu ou préparer son ordre du jour."),
      step(PAGE_ACTIONS, "Agir", "Crée une nouvelle édition ou modifie le type."),
    ],
  },
  {
    id: "decisions",
    title: "Les décisions",
    matches: [/^\/decisions$/],
    intro: "Le registre de ce que le collectif a décidé, toutes réunions confondues. Tu y vois les décisions des réunions auxquelles tu as accès.",
    sections: [
      {
        title: "Retrouver une décision",
        points: [
          "Cherche un mot, ou filtre par pôle, par personne et par type de réunion.",
          "« En vigueur » montre ce qui tient toujours ; « Remplacées » garde la mémoire de ce qui a changé.",
        ],
      },
      {
        title: "Tenir le registre à jour",
        points: [
          "Avec « Modifier », dis qui porte la décision, pour quel pôle, et laquelle la remplace si vous avez changé d'avis.",
          "Une ligne du compte rendu s'est glissée là par erreur ? « Ce n'est pas une décision » la retire, sans toucher au compte rendu.",
        ],
      },
    ],
    tour: [
      step(PAGE_TITLE, "Le registre", "Ce qui est consigné en séance et ce que disent les comptes rendus arrive ici tout seul."),
      step(['[data-help="decision-filters"]'], "Chercher et filtrer", "Par mot, pôle, personne ou type de réunion."),
      step(['[data-testid="decision-list"]'], "Réunion par réunion", "Les plus récentes d'abord. Le titre ouvre la réunion."),
    ],
  },
  {
    id: "meeting-voices",
    title: "Les voix du transcript",
    matches: [/^\/meetings\/\d+\/voices$/],
    intro: "Le transcript d'une réunion reconnaît des voix. Ici, tu dis qui parlait, pour que le compte rendu cite les bonnes personnes.",
    sections: [
      {
        title: "Attribuer une voix",
        points: [
          "Écoute un extrait, puis choisis la personne qui parle.",
          "Pour quelqu'un qui n'a pas de compte, ajoute son nom : il sera repris dans le compte rendu.",
        ],
      },
    ],
    tour: [step(PAGE_TITLE, "Qui parle ?", "Chaque voix détectée attend un nom. Le compte rendu les reprendra.")],
  },
  {
    id: "event-form",
    title: "Créer ou modifier un événement",
    matches: [/^\/events\/new$/, /^\/events\/\d+\/edit$/],
    intro: "Un événement a un titre, une date, un lieu et des personnes. Coché « réunion », il reçoit un ordre du jour et un compte rendu.",
    sections: [
      {
        title: "L'essentiel",
        points: [
          "Le pôle est facultatif : il colore l'événement dans l'agenda et le range avec son pôle.",
          "« Sur plusieurs jours » couvre un stage ou un week-end. « Répéter » en fait une série.",
          "Les organisateur·rices peuvent modifier l'événement ; les participant·es sont invité·es.",
        ],
      },
      {
        title: "Pour aller plus loin",
        points: [
          "« Inscriptions publiques » ouvre un formulaire pour les personnes extérieures au collectif.",
          "La logistique (rendez-vous, à emporter) part dans l'invitation.",
          "Supprimer un événement se fait tout en bas, avec confirmation.",
        ],
      },
    ],
    tour: [
      step(['[data-testid="event-title"]'], "Le titre", "Court et parlant : il s'affiche tel quel dans l'agenda et dans les invitations."),
      step(['[data-testid="event-start-date"]'], "Quand", "La date et l'heure de début, puis la fin. Coche « Toute la journée » si l'heure ne compte pas."),
      step(['[data-testid="event-repeat-chip"]'], "Répéter", "Fais-en une série : chaque semaine, chaque mois, jusqu'à la date de ton choix."),
      step(['[data-testid="event-meeting-mode"]'], "Une réunion ?", "Coche pour lui donner un ordre du jour, une vue réunion et un compte rendu."),
      step(['[data-testid="event-organizers"]'], "Qui organise", "Ces personnes peuvent modifier l'événement et mener la réunion."),
      step(['[data-testid="event-participants"]'], "Les invité·es", "Elles reçoivent l'invitation et le retrouvent dans leur agenda."),
      step(['[data-testid="event-submit"]', 'main form button[type="submit"]'], "Enregistrer", "L'événement apparaît aussitôt dans l'agenda du collectif."),
    ],
  },
  {
    id: "event-registration-form",
    title: "Le formulaire d'inscription d'un événement",
    matches: [/^\/events\/\d+\/registration-form$/],
    intro: "Pour un événement ouvert au public, tu composes ici le formulaire que les personnes remplissent pour s'inscrire.",
    sections: [
      {
        title: "Composer",
        points: [
          "Le prénom, le nom et l'e-mail sont toujours demandés. Le téléphone, à toi de voir.",
          "Ajoute tes propres questions : texte, choix, liste, case à cocher, nombre ou date.",
          "La page de remerciement et l'e-mail de confirmation se personnalisent aussi.",
        ],
      },
    ],
    tour: [
      step(['[data-testid="form-builder-title"]'], "Le titre", "Ce que voit la personne en ouvrant le formulaire."),
      step(['[data-testid="form-builder-base-fields"]'], "Les champs de base", "Toujours demandés. Choisis si le téléphone l'est aussi."),
      step(['[data-testid="form-builder-palette"]'], "Ajouter une question", "Choisis le type de champ, puis écris la question."),
      step(['[data-testid="form-builder-thanks"]'], "Après l'envoi", "Le message de la page de remerciement."),
      step(['[data-testid="form-builder-email"]'], "L'e-mail de confirmation", "Envoyé à chaque inscription, avec les infos pratiques."),
      step(['[data-testid="form-builder-save"]'], "Enregistrer", "Le formulaire public est mis à jour tout de suite."),
    ],
  },
  {
    id: "event-registrations",
    title: "Les inscriptions d'un événement",
    matches: [/^\/events\/\d+\/registrations$/],
    intro: "La liste des personnes inscrites par le formulaire public, et l'état de ce formulaire.",
    sections: [
      {
        title: "Suivre les inscriptions",
        points: [
          "Ouvre ou ferme les inscriptions publiques, et copie le lien du formulaire à partager.",
          "Le jour même, pointe les présences ; « Excusé·e » garde une trace des absences prévenues.",
          "Exporte la liste en CSV pour un tableur.",
        ],
      },
    ],
    tour: [
      step(PAGE_TITLE, "Les inscriptions", "Toutes les personnes inscrites à cet événement."),
      step(['[data-testid="event-registrations-status"]'], "Le formulaire public", "Ouvre-le, ferme-le, ou copie son lien pour le partager."),
      step(["main table", "main ul"], "La liste", "Chaque inscription, avec ses réponses. Pointe les présences le jour venu."),
    ],
  },
  {
    id: "collective-messages",
    title: "Les discussions du collectif",
    matches: [/^\/messages$/],
    intro: "Les messages adressés à tout le collectif : annonces, nouvelles, propositions, questions. Ils restent, à l'inverse de la Messagerie qui défile.",
    sections: [
      {
        title: "Lire",
        points: [
          "Les messages « En cours » sont les vivants ; « Archivés » garde les anciens.",
          "La recherche trouve un message par son titre ou son contenu.",
        ],
      },
      {
        title: "Écrire",
        points: [
          "« Nouveau message » : un titre, une catégorie (Annonce, Question, Proposition…) et le texte.",
          "Les personnes abonnées sont notifiées ; chacun·e peut commenter en dessous.",
        ],
      },
    ],
    tour: [
      step(PAGE_ACTIONS, "Nouveau message", "Écris au collectif : une annonce, une nouvelle, une question."),
      step(['main input[aria-label="Chercher dans les messages"]'], "Chercher", "Retrouve un message par ses mots."),
      step(["main ul", "main ol"], "Les messages", "Ouvre un message pour le lire et y répondre."),
    ],
  },
  {
    id: "collective-message-write",
    title: "Écrire un message",
    matches: [/^\/messages\/new$/, /^\/messages\/\d+\/edit$/, /^\/projects\/\d+\/messages\/new$/, /^\/projects\/\d+\/messages\/\d+\/edit$/],
    intro: "Un message a un titre, une catégorie facultative et un texte mis en forme. Tu choisis qui le reçoit.",
    sections: [
      {
        title: "Bien écrire",
        points: [
          "Un titre qui dit l'essentiel : c'est souvent tout ce qu'on lira dans la notification.",
          "La catégorie aide à trier : Annonce, Pour info, Proposition, Question…",
          "Glisse une image ou un fichier dans le texte ; mentionne quelqu'un avec @.",
        ],
      },
      {
        title: "Envoyer",
        points: ["Choisis qui est notifié. Tu peux aussi garder le message en brouillon et le publier plus tard."],
      },
    ],
    tour: [
      step(BREADCRUMB, "Où il sera rangé", "Le fil d'Ariane dit où ce message sera publié."),
      step(["main form"], "Le message", "Titre, catégorie, texte. Mentionne quelqu'un avec @ pour le prévenir."),
      step(['main form button[type="submit"]'], "Publier", "Le message est publié et les personnes choisies sont notifiées."),
    ],
  },
  {
    id: "collective-message",
    title: "Un message",
    matches: [/^\/messages\/\d+$/, /^\/projects\/\d+\/messages\/\d+$/],
    intro: "Un message et sa discussion. Les commentaires s'ajoutent en dessous et notifient les personnes qui suivent.",
    sections: [
      {
        title: "Réagir",
        points: [
          "Commente en bas de page ; mentionne quelqu'un avec @ pour attirer son attention.",
          "« Vu par » dit qui a déjà lu le message.",
          "Le menu ⋯ permet de suivre ou ne plus suivre, d'archiver, de déplacer ou de copier le lien.",
        ],
      },
    ],
    tour: [
      step(PAGE_TITLE, "Le message", "Son titre, sa catégorie et son auteur·rice."),
      step(['main [aria-label="Gestes sur le message"]'], "Les gestes", "Modifier, archiver, déplacer, suivre ou ne plus suivre."),
      step(['[data-testid="lecteurs"]'], "Vu par", "Les personnes qui l'ont déjà lu."),
      step(['main [aria-label="À propos de ce message"]'], "À propos", "Qui suit le message et qui sera notifié d'un commentaire."),
    ],
  },
  {
    id: "message-categories",
    title: "Les catégories de messages",
    matches: [/^\/messages\/categories$/, /^\/projects\/\d+\/messages\/categories$/],
    intro: "Les catégories aident à trier les messages. Chacune a un emoji et un nom.",
    sections: [
      {
        title: "Modifier",
        points: [
          "Change l'emoji ou le nom d'une catégorie, ou retire-la.",
          "Ajoute une catégorie en bas de la liste.",
          "« Nouvelles du mois » est réservée aux admins : elle part par e-mail à tous les membres.",
        ],
      },
    ],
    tour: [
      step(['[data-testid="category-list"]'], "Les catégories", "Change l'emoji ou le nom, puis enregistre la ligne."),
      step(['main form[aria-label="Ajouter une catégorie"]'], "Ajouter", "Une nouvelle catégorie, proposée à chaque nouveau message."),
    ],
  },
  {
    id: "mail",
    title: "Mail",
    matches: [/^\/mail(\/.*)?$/],
    intro: "Les boîtes mail que l'équipe traite ensemble. Chacun voit ce qui l'attend, toutes boîtes confondues.",
    sections: [
      {
        title: "Qui s'en occupe",
        points: [
          "« À attribuer » rassemble les emails que personne n'a pris. Clique sur « Attribuer », puis « Je m'en occupe », ou choisis quelqu'un.",
          "« À moi » rassemble les tiens, quelle que soit la boîte.",
        ],
      },
      {
        title: "Où ça en est",
        points: [
          "« Traité » range la conversation, dans Gmail aussi. Elle revient si la personne réécrit.",
          "« En attente » la met de côté. Avec un rappel, elle revient à la date choisie.",
          "Répondre ou archiver depuis Gmail la passe aussi en « Traité ».",
        ],
      },
      {
        title: "Retrouver un email",
        points: [
          "Le champ « Chercher un email » cherche dans toutes les boîtes, traités compris.",
          "Affine par boîte, par expéditeur, par date ou « Avec pièce jointe ». Les filtres suffisent, sans rien écrire : l'icône à droite du champ y mène.",
        ],
      },
      {
        title: "Répondre et écrire",
        points: [
          "L'email part de l'adresse de la boîte, signé de ton prénom ou de ta signature : « Compléter ma signature », sous le texte, la règle une fois pour toutes. « Envoyer et traiter » range la conversation, « Envoyer et attendre » la met en attente d'une réponse.",
          "Sous le texte : gras, italique, liste à puces, liste numérotée, image, lien. Ou au clavier : ⌘ B, ⌘ I, ⌘ K, « - » ou « 1. » en début de ligne. Dans une liste, Tab décale d'un niveau.",
          "Glisse ou colle des fichiers sur le texte : une image s'y place, le reste part en pièce jointe. Tu peux ensuite déplacer l'image, ou la retirer avec sa croix. 18 Mo au plus par email.",
          "La flèche en haut d'un email le fait suivre à quelqu'un d'autre, en entier et avec ses pièces jointes. L'envoi ouvre sa propre conversation, et la première garde la trace.",
          "« Cci », à côté de « Cc », met en copie cachée : les autres destinataires ne voient pas ces adresses, l'équipe oui.",
          "Tu as 10 secondes pour annuler un envoi. Un email commencé reste en brouillon sur cet appareil.",
          "Le calendrier à côté du trombone programme l'envoi. Jusque-là, l'email reste dans la conversation et dans « Envoyés », où tu peux le modifier. Si quelqu'un écrit avant l'heure, il ne part pas et tu reçois une notification.",
          "Si quelqu'un écrit ou répond pendant que tu rédiges, My Semisto te le montre avant d'envoyer.",
          "Une conversation sans responsable devient la tienne quand tu y réponds.",
        ],
      },
      {
        title: "Faire relire un email",
        points: [
          "« Faire relire », à côté d'« Envoyer », confie ton texte à un·e collègue, avec un mot si tu veux. Il l'attend dans « Relectures », avec une notification.",
          "La personne qui relit corrige directement dans le texte. « C'est bon » te le rend : « Voir les corrections » montre ce qui a changé, et tu envoies. Elle peut aussi l'envoyer elle-même.",
          "Une question sur le texte ? Commente l'email : seule l'équipe le voit. « Reprendre le texte » te le rend avant la fin de la relecture.",
        ],
      },
      {
        title: "Les brouillons de Claude",
        points: [
          "Demande à Claude d'écrire un email depuis ta boîte ou une boîte partagée : il laisse un brouillon dans « Brouillons », et te donne le lien. Rien ne part sans toi.",
          "Corrige directement dans le texte, il s'enregistre tout seul. Puis envoie, fais relire, ou « Supprimer ».",
          "Les brouillons laissés dans Gmail ces 30 derniers jours arrivent au même endroit. Ce que tu corriges ici change aussi dans Gmail.",
          "Le brouillon d'une boîte partagée est visible par toute l'équipe, celui de ta boîte personnelle par toi uniquement.",
          "Claude ne trouve pas les boîtes mail ? Déconnecte puis reconnecte My Semisto une fois dans les réglages de Claude.",
        ],
      },
      {
        title: "Les réponses types",
        points: [
          "L'icône à côté du trombone, dans une réponse ou un nouvel email, propose les textes que l'équipe réutilise dans cette boîte. Le prénom se remplit tout seul.",
          "Tu viens d'écrire un texte qui resservira ? « Garder mon texte comme réponse type », dans le même menu. Le crayon la corrige, pour tout le monde.",
        ],
      },
      {
        title: "Nova t'aide",
        points: [
          "« Rédiger avec Nova », dans la réponse, prépare un brouillon à partir de la conversation, des réponses types et de l'agenda de l'Academy. Si tu as écrit quelques notes, elle part de là. Tu relis, tu corriges et tu envoies : elle n'envoie jamais.",
          "Dans un commentaire, écris @Nova pour un résumé, un brouillon ou une recherche : « @Nova a-t-on déjà répondu à cette commune ? »",
          "Dans ta boîte personnelle, elle ne lit une conversation que si tu lui demandes un brouillon, et toi seul·e le vois. Elle ne range ni ne modifie rien.",
        ],
      },
      {
        title: "Plusieurs conversations à la fois",
        points: [
          "La case à côté du titre de la liste permet d'en cocher plusieurs, puis de les attribuer, les transférer, les traiter ou les supprimer ensemble. La touche Majuscule coche toutes celles entre deux clics.",
          "Sur ordinateur, glisse une conversation, ou celles que tu as cochées, sur une boîte.",
        ],
      },
      {
        title: "Répondre à une invitation",
        points: [
          "Une invitation Google, Outlook ou Apple s'affiche avec sa date et son lieu. « Oui », « Peut-être » ou « Non » : l'organisateur reçoit ta réponse par email, et tu peux changer d'avis.",
          "Une invitation acceptée apparaît dans l'agenda de My Semisto, avec « (peut-être) » si tu hésites. Celle d'une boîte partagée est visible par les personnes qui ont accès à Mail, celle de ta boîte personnelle par toi uniquement.",
          "Si l'organisateur déplace ou annule le rendez-vous, l'agenda suit dès que son email arrive.",
        ],
      },
      {
        title: "Supprimer, signaler un spam",
        points: [
          "Le menu ··· d'une conversation contient « Supprimer » et « Signaler comme spam ». Pour plusieurs à la fois, coche-les dans la liste. Gmail suit quelques secondes après.",
          "« Corbeille » les garde 30 jours, avec ce que l'équipe supprime depuis Gmail. « Remettre dans la boîte » leur rend leur statut et leur responsable. Ensuite, Gmail les efface pour de bon.",
          "L'onglet « Spam » montre aussi ce que Gmail a écarté tout seul. Un vrai email s'y est perdu ? « Ce n'est pas un spam » le ramène dans la boîte.",
          "Si la personne réécrit dans une conversation supprimée, elle revient avec le nouvel email.",
        ],
      },
      {
        title: "Transférer vers une autre boîte",
        points: [
          "La flèche en haut de la conversation la déplace dans une autre boîte, dans Gmail aussi, avec ses pièces jointes et ses commentaires.",
          "Choisis au passage la personne qui prend le relais. Ton correspondant ne voit rien. « Annuler » la ramène.",
          "La réponse part de la nouvelle adresse. S'il écrit encore à l'ancienne, son email rejoint la conversation transférée.",
        ],
      },
      {
        title: "Les newsletters",
        points: [
          "L'icône journal en haut d'une conversation range la newsletter : les numéros déjà reçus et les prochains quittent les boîtes pour « Newsletters », et prennent ce libellé dans Gmail.",
          "Chaque numéro a ses commentaires, sous « Ce qui nous inspire ». Un numéro reçu dans deux boîtes n'apparaît qu'une fois.",
          "« Ce n'est pas une newsletter » remet tout dans les boîtes. « Désabonner Semisto » arrête les envois.",
        ],
      },
      {
        title: "Ta boîte personnelle",
        points: [
          "« Connecter ma boîte », sous les boîtes partagées, ajoute ton adresse à l'espace Mail. Toi seul·e la vois, pas même les admins.",
          "Transfère un email vers une boîte partagée pour que l'équipe s'en occupe. S'il y a une suite, elle arrive chez toi : transfère-la aussi, elle rejoint la conversation.",
          "Une notification t'annonce chaque nouvel email d'une personne. Les newsletters et les messages automatiques arrivent en silence. Pour l'arrêter : Compte, « Notifications », « Nouvel email dans ma boîte personnelle ».",
          "Le menu à côté de l'adresse la déconnecte : la copie est effacée d'ici, rien ne change dans Gmail.",
        ],
      },
      {
        title: "Qui m'écrit",
        points: [
          "Clique sur le nom de l'expéditeur pour voir sa fiche, ses inscriptions, ses projets et ses autres conversations.",
          "« Créer le contact » apparaît à côté de son adresse quand la personne n'est pas dans nos contacts. La fiche se remplit avec sa signature. Si quelqu'un porte déjà ce nom, tu peux ajouter l'adresse à sa fiche.",
          "Il faut l'accès aux Contacts pour voir et créer les fiches, et l'accès à l'Academy pour les inscriptions.",
        ],
      },
      {
        title: "Une tâche, un fichier à garder",
        points: [
          "Le menu ··· d'une conversation contient « Créer une tâche » : pour toi, dans les tâches du collectif ou dans un projet. La tâche garde le lien vers l'email, et la conversation montre la tâche.",
          "Le dossier à côté d'une pièce jointe la copie dans la Bibliothèque ou dans les documents d'un projet. « Tout ranger » les copie ensemble.",
        ],
      },
      {
        title: "En parler entre nous",
        points: [
          "« Commenter » ouvre un échange sur fond jaune, sous l'email. Seule l'équipe le voit.",
          "Écris @ puis un prénom pour appeler quelqu'un. La personne le voit dans « Pour toi ».",
          "« Pour toi » te signale aussi une conversation qu'on t'attribue, une réponse reçue dans une conversation à toi et un rappel arrivé à sa date.",
        ],
      },
    ],
    tour: [
      step(['main nav[aria-label="Boîtes mail"]'], "Les boîtes", "Ce qui est à toi, ce qui reste à attribuer, puis chaque boîte."),
      step(['main nav[aria-label="Statut"]'], "Les trois états", "À traiter, en attente ou traité."),
      step(['[data-testid="mail-list"]'], "Les conversations", "Un point violet : tu ne l'as pas encore lue."),
    ],
  },
  {
    id: "messaging",
    title: "La Messagerie",
    matches: [/^\/messaging(\/.*)?$/],
    intro: "Les conversations au fil de l'eau : les canaux des équipes et des projets, et les messages directs.",
    sections: [
      {
        title: "Les conversations",
        points: [
          "Les canaux rassemblent une équipe ou un projet ; les messages directs, deux personnes ou plus.",
          "Réponds dans un fil pour ne pas mélanger les sujets. « Fils » rassemble ceux que tu suis.",
          "« Garder de côté » met un message de côté pour plus tard, et peut en faire une tâche.",
          "« Projets de design » montre les discussions des cartes de Terranova, avec leurs fils et les endroits dont on parle. Tu y réponds ici ou dans Terranova : ce sont les mêmes messages.",
          "Un projet s'ouvre toujours sur « Équipe ». « Avec le client », en ocre, est lu par le client : le bouton dit à qui tu écris, et tu peux annuler l'envoi pendant 10 secondes. Pour inviter quelqu'un, passe par Terranova.",
          "La cloche en haut d'une de ces discussions dit ce qui te prévient : tous les messages, tes mentions, ou rien. Le choix vaut aussi dans Terranova.",
        ],
      },
      {
        title: "Écrire",
        points: [
          "Entrée envoie, Maj+Entrée va à la ligne ; dans une liste, Maj+Entrée ajoute un élément. Ton brouillon est gardé si tu changes de conversation.",
          "Mentionne quelqu'un avec @, ou tout le canal avec @canal.",
        ],
      },
    ],
    tour: [
      step(['main nav[aria-label="Conversations"]'], "Tes conversations", "Les canaux et les messages directs. Un point signale du nouveau."),
      step(['main nav[aria-label="Conversations"] input'], "Trouver", "Tape un nom pour ouvrir vite une conversation."),
      step(['[data-testid="ecrit-colonne"]', "main form", "main h2"], "La conversation", "Les messages, et le champ pour écrire en bas."),
    ],
  },
  {
    id: "notifications-history",
    title: "L'historique des notifications",
    matches: [/^\/notifications\/history$/],
    intro: "Toutes les notifications que tu as reçues, y compris celles déjà lues dans « Pour toi ».",
    sections: [
      {
        title: "Retrouver",
        points: [
          "« Nouveautés pour toi » liste ce que tu n'as pas encore lu ; « Précédentes », le reste.",
          "Active les notifications sur cet appareil pour être prévenu·e même quand My Semisto est fermé.",
          "Choisis ce qui te notifie dans Compte, « Notifications ».",
        ],
      },
    ],
    tour: [
      step(['[data-testid="historique-nouveautes"]'], "Les nouveautés", "Ce que tu n'as pas encore lu."),
      step(['[data-testid="historique-precedentes"]'], "Les précédentes", "Tout ce que tu as déjà vu, pour retrouver une info."),
      step(['main nav[aria-label="Autres écrans de notifications"]'], "Les autres écrans", "Retourne à « Pour toi », ouvre la Messagerie ou active les notifications sur cet appareil."),
    ],
  },
  {
    id: "search",
    title: "La recherche",
    matches: [/^\/search$/],
    intro: "La recherche trouve un projet, une personne, une tâche, un document ou un message, partout où tu as accès.",
    sections: [
      {
        title: "Chercher",
        points: [
          "Ouvre-la depuis n'importe quel écran avec ⌘J (Ctrl+J), ou la loupe de la barre de gauche.",
          "Les flèches parcourent les résultats, Entrée ouvre le premier.",
        ],
      },
    ],
  },
  {
    id: "hubs",
    title: "Mes hubs",
    matches: [/^\/hubs$/],
    intro: "Un hub est un collectif Semisto. Si tu fais partie de plusieurs, tu passes de l'un à l'autre ici.",
    sections: [
      {
        title: "Changer de hub",
        points: [
          "Choisis un hub pour y travailler : les projets, l'agenda et les personnes sont propres à chacun.",
          "Ton compte, lui, est le même partout.",
        ],
      },
    ],
    tour: [step(['[data-testid="hub-list"]'], "Tes hubs", "Le hub courant est signalé. Clique sur un autre pour y passer.")],
  },
];
