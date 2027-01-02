// Academy: activities, types, directory, ideas, reporting, settings, Semisto
// Experience, and the inner screens of a session. The session's own pages come
// first: they are more precise than the general session article (first.ts).
import { BREADCRUMB, COMMENTS, MAIN_FORM, PAGE_ACTIONS, PAGE_TITLE, SECTION_TABS, SUBMIT, section, step, type HelpArticle } from "../types";

const S = String.raw`^\/academy\/sessions\/\d+\/`;
const session = (rest: string) => new RegExp(`${S}${rest}$`);
const A = String.raw`^\/academy`;
const academy = (rest: string) => new RegExp(`${A}${rest}$`);

const SUBTABS = ['main [data-help="section-subtabs"]'];
const SESSION_TABS = step(['[data-help="session-tabs"]'], "Le reste de la session", "Participant·es, programme, organisation, argent : chaque page a sa propre aide.");
const ACADEMY_TABS = step(SECTION_TABS, "Les sections d'Academy", "Activités, tâches, annuaire, idées, reporting, documents et réglages.");

const SESSION_ARTICLES: HelpArticle[] = [
  {
    id: "academy-attendance",
    title: "Les présences",
    matches: [session("attendance")],
    intro: "Qui était là, séance par séance. Une ligne par personne, une colonne par séance.",
    sections: [
      section(
        "Remplir la grille",
        "Une case se bascule d'un clic : présent·e, absent·e, ou pas encore renseigné.",
        "Le jour même, passe plutôt par « Jour J » : une liste pensée pour le téléphone, à l'accueil.",
      ),
    ],
    tour: [
      step(['main [aria-labelledby="legende"]', '[data-testid="legende"]'], "La légende", "✓ présent·e, ✗ absent·e, un point tant que rien n'est noté."),
      step(['[data-testid="grille"]', "main table"], "La grille", "Clique sur une case pour la faire changer d'état."),
      SESSION_TABS,
    ],
  },
  {
    id: "academy-day",
    title: "Le Jour J",
    matches: [session("day-of")],
    intro: "L'écran de l'accueil, à garder sur ton téléphone : coche les personnes au fur et à mesure qu'elles arrivent.",
    sections: [
      section(
        "À l'accueil",
        "Choisis la séance, puis touche ✓ devant chaque personne qui arrive. Le compteur suit.",
        "Ce que tu coches ici remplit la grille des présences.",
        "« Écrire au groupe » prévient tout le monde d'un coup, pour un changement de dernière minute.",
      ),
    ],
    tour: [
      step(['main nav[aria-label="Séances"]'], "La séance", "Change de date si la session compte plusieurs séances."),
      step(['[data-testid="compteur"]'], "Le compteur", "Combien de personnes sont arrivées, sur combien d'attendues."),
      step(['[data-testid="personnes"]'], "Les arrivées", "Touche ✓ quand la personne est là. Un second toucher corrige."),
    ],
  },
  {
    id: "academy-session-program",
    title: "Le déroulement d'une session",
    matches: [session("program")],
    intro: "Ce qui se passe, jour par jour : l'heure, le contenu et qui anime. Une semaine Focus a cinq jours, une journée en a un.",
    sections: [
      section(
        "Écrire le programme",
        "Les jours viennent des séances de la session : une séance de plusieurs jours en ouvre un par date.",
        "« Ajouter et continuer » enchaîne les moments sans refermer la fenêtre : le suivant commence quand le précédent finit.",
        "Un moment sans heure vaut pour toute la journée : pratique pour noter le thème du jour.",
      ),
      section(
        "Le montrer aux participant·es",
        "« Montrer aux participant·es » l'affiche sur la page de l'activité, dans My Semisto. Avant cela, seule l'équipe le voit.",
        "Si les dates changent, un jour peut se retrouver hors de la session : déplace tout son contenu d'un coup.",
      ),
    ],
    tour: [
      step(['[data-testid="program-add"]'], "Ajouter un moment", "Une heure, un titre, qui anime. Un clic sur un moment le corrige."),
      step(['[data-testid="program-share"]'], "Partager", "Les participant·es ne voient le déroulement qu'une fois ce réglage activé."),
      SESSION_TABS,
    ],
  },
  {
    id: "academy-session-budget",
    title: "Le budget d'une session",
    matches: [session("budget")],
    intro: "Ce qu'on prévoit de dépenser, ce qui l'est déjà, et le résultat à attendre, hors TVA.",
    sections: [
      section(
        "Prévoir une dépense",
        "« Ajouter une dépense prévue » note un coût avant qu'il existe. Il compte aussi dans le calcul du prix.",
        "Avec une date, il entre dans la trésorerie prévue. Il n'entre jamais dans la comptabilité ni dans le bilan.",
      ),
      section(
        "Quand la facture arrive",
        "En la saisissant dans l'Administratif sur cette session, dis quelle dépense prévue elle paie : le réel remplace le prévu.",
        "Une facture que rien n'annonçait apparaît comme « Pas prévue ».",
      ),
    ],
    tour: [
      step(['[data-testid="budget-figures"]'], "Où on va atterrir", "Les recettes, moins ce qui est dépensé et ce qui reste à venir."),
      step(['[data-testid="budget-add"]'], "Noter ce qui va venir", "Une dépense prévue se corrige ensuite d'un clic sur sa ligne."),
      SESSION_TABS,
    ],
  },
  {
    id: "academy-session-finances",
    title: "Le bilan d'une session",
    matches: [session("finances")],
    intro: "Ce qui est rentré, ce qui reste dû et ce qui a été dépensé, pour cette session seulement.",
    sections: [
      section(
        "Lire le bilan",
        "Encaissé, autres recettes, dépenses et solde net : les quatre chiffres du haut résument tout, hors TVA.",
        "Dans les inscriptions, les impayés viennent en tête : ce sont les personnes à relancer.",
      ),
      section(
        "Recettes et dépenses",
        "Une facture ou un frais apparaît ici dès qu'il est rattaché à cette session.",
        "Le bilan sert de base au partage entre le pôle Academy et le pot commun.",
      ),
    ],
    tour: [
      step(['main section[aria-labelledby="bilan-resume"]', '[data-testid="bilan-resume"]'], "En quatre chiffres", "Encaissé, autres recettes, dépenses et solde net."),
      step(['main section[aria-labelledby="bilan-attendu"]', '[data-testid="bilan-attendu"]'], "Ce qui reste à encaisser", "La différence entre ce que les inscriptions engagent et ce qui est payé."),
      step(['[data-testid="bilan-inscriptions"]'], "Personne par personne", "Les impayés sont en tête de liste."),
      step(['[data-testid="bilan-depenses"]'], "Les dépenses", "Ce que la session a coûté, pièce par pièce."),
    ],
  },
  {
    id: "academy-session-price",
    title: "Le prix d'une session",
    matches: [session("pricing")],
    intro: "Le prix de base, l'acompte, les autres tarifs et les packs, avec une aide pour calculer un prix qui tient la route.",
    sections: [
      section(
        "Régler le prix",
        "Un acompte vide veut dire : paiement intégral à l'inscription.",
        "Le paiement en plusieurs fois laisse la personne choisir ses mensualités ; elles sont ensuite prélevées automatiquement.",
        "Un pack permet de venir à plusieurs à prix réduit : un duo, une famille.",
      ),
      section("Calculer le prix", "En bas, le calcul part des coûts habituels de ce type d'activité. Ajuste les lignes utiles, laisse les autres à zéro."),
    ],
    tour: [
      step(['main section[aria-labelledby="prix-base"]', "main form"], "Le prix de base", "Prix, acompte, TVA et l'intitulé que lit la personne qui s'inscrit."),
      step(['main section[aria-labelledby="prix-autres"]'], "Les autres tarifs", "Un tarif enfant, une bourse… avec un quota de places si besoin."),
      step(['main section[aria-labelledby="prix-packs"]'], "Les packs", "Pour s'inscrire à plusieurs."),
      step(['main section[aria-labelledby="prix-calcul"]'], "Le calcul", "Les coûts d'un côté, le prix à demander de l'autre."),
    ],
  },
  {
    id: "academy-session-settings",
    title: "Les réglages d'une session",
    matches: [session("settings")],
    intro: "Tout ce qui définit la session : ses dates, son type, son lieu, son statut, ses places et ses animateurs.",
    sections: [
      section(
        "Statut et inscriptions",
        "Le statut suit la vie de la session : planifiée, publiée, confirmée, terminée ou annulée.",
        "Les inscriptions sont ouvertes, sur invitation, ou fermées. 0 place veut dire illimité.",
      ),
      section(
        "L'équipe",
        "Les animateurs viennent du Réseau Academy. Avec un compte My Semisto, ils voient l'activité et peuvent y déposer des documents.",
      ),
      section("Supprimer", "Tout en bas. Une session qui a des inscrit·es ne se supprime pas : annule-la plutôt."),
    ],
    tour: [
      step(['main section[aria-labelledby="reglages-session"]'], "La session", "Son nom et ses dates. Les séances se gèrent à part."),
      step(['main section[aria-labelledby="reglages-type"]'], "Type et lieu", "Le type apporte la couleur, les prix de départ et le workflow."),
      step(['main section[aria-labelledby="reglages-prix"]'], "Le prix", "Un résumé, avec le lien pour tout régler."),
      step(['main section[aria-labelledby="reglages-details"]'], "Statut, inscription, places", "C'est ici qu'on ouvre ou ferme les inscriptions."),
    ],
  },
  {
    id: "academy-session-workflow",
    title: "Le workflow d'une session",
    matches: [session("workflow")],
    intro: "Le fil des étapes de la session : les tâches à faire, les e-mails qui partent, les rendez-vous à tenir, chacun à sa date.",
    sections: [
      section(
        "Lancer",
        "Rien ne part tant que tu n'as pas lancé le workflow.",
        "Une fois lancé, les tâches naissent dans l'onglet Tâches, les événements dans l'agenda, et les e-mails partent à l'heure dite.",
        "Un e-mail dont la date est déjà passée ne part jamais.",
      ),
      section("D'où viennent les étapes", "Du type d'activité. Pour changer le modèle, ouvre le type puis « Workflow » : les prochaines sessions suivront."),
    ],
    tour: [
      step(['main section[aria-labelledby="titre-workflow"]', "#titre-workflow"], "Les étapes", "Dans l'ordre, avec ce qui est fait et ce qui reste à faire."),
      step(['main section[aria-labelledby="titre-lancer"]', "#titre-lancer"], "Le lancement", "Le feu vert : avant lui, rien ne part."),
      step(['main section[aria-labelledby="titre-publier"]', "#titre-publier"], "Publier", "Ce qui manque encore avant de publier la session."),
      SESSION_TABS,
    ],
  },
  {
    id: "academy-session-email",
    title: "Un e-mail aux participant·es",
    matches: [session("messages\\/(new|\\d+)")],
    intro: "Un message écrit d'ici part de formations@semisto.org. Les réponses arrivent à la même adresse.",
    sections: [
      section(
        "Écrire",
        "Les destinataires cochés d'office sont les inscriptions en cours, sans la liste d'attente ni les annulations.",
        "En Cci, chacun·e ne voit que formations@semisto.org.",
        "Tu peux joindre des fichiers : un plan d'accès, une liste de matériel.",
      ),
      section("Après l'envoi", "Ouvre un message envoyé pour voir qui l'a reçu, et relancer un envoi en échec."),
    ],
    tour: [
      step(['[data-testid="message-recipients"]'], "Les destinataires", "Décoche les personnes qui ne sont pas concernées."),
      step(['[data-testid="message-mode"]'], "Qui voit qui", "En Cci, les adresses restent cachées. C'est le choix prudent."),
      step(['[data-testid="message-body"]', '[data-testid="message-corps"]'], "Le message", "Va droit au but : la date, le lieu, ce qu'il faut emporter."),
      step(['[data-testid="message-files"]'], "Les pièces jointes", "Un plan, une liste de matériel : seulement si c'est utile."),
      step(['main section[aria-labelledby="message-recu-titre"]'], "Qui l'a reçu", "L'état de l'envoi, personne par personne."),
    ],
  },
  {
    id: "academy-session-emails",
    title: "Les e-mails d'une session",
    matches: [session("emails")],
    intro: "Ce qui est parti aux inscrit·es, et ce qui va partir. Presque tout s'envoie automatiquement.",
    sections: [
      section(
        "Automatique ou écrit à la main",
        "Automatiques : la confirmation à l'inscription, le rappel avant chaque séance, la relance du solde, la demande de retour.",
        "« Écrire aux participant·es » sert pour le reste : infos pratiques, changement de lieu, matériel à emporter.",
      ),
      section("Régler", "Les e-mails automatiques s'activent ou se coupent sur le type d'activité, pour toutes ses sessions."),
    ],
    tour: [
      step(['[data-testid="emails-ecrits"]'], "Tes messages", "Ceux que l'équipe a écrits, et le bouton pour en écrire un."),
      step(['[data-testid="emails-avenir"]'], "Ce qui va partir", "Les prochains envois automatiques."),
      SESSION_TABS,
    ],
  },
  {
    id: "academy-session-tasks",
    title: "Les tâches d'une session",
    matches: [session("tasks")],
    intro: "Ce qu'il faut préparer pour cette session. Chaque tâche apparaît aussi dans « Mes tâches » de la personne qui la porte.",
    sections: [
      section(
        "Organiser",
        "Cette activité n'a qu'une liste, la même que dans la section « Tâches ». Range ses tâches en groupes : logistique, supports, suivi des participants…",
        "« Partir d'un modèle » dépose d'un coup les étapes qu'on refait à chaque session.",
        "Si le workflow est lancé, ses tâches arrivent ici toutes seules.",
      ),
    ],
    tour: [
      step(['main section[aria-labelledby="session-taches-titre"]', "#session-taches-titre"], "Les tâches", "Coche une tâche faite, clique dessus pour l'ouvrir."),
      SESSION_TABS,
    ],
  },
  {
    id: "academy-session-documents",
    title: "Les documents d'une session",
    matches: [session("documents")],
    intro: "Les supports de la session. Ce que tu déposes ici, les inscrit·es le retrouvent dans leur espace My Semisto.",
    sections: [section("Quoi déposer", "Les supports de cours, la liste de matériel, le plan d'accès.", "Garde pour l'équipe ce qui n'est pas destiné aux participant·es : range-le dans la Bibliothèque ou dans le projet.")],
    tour: [
      step(['main section[aria-labelledby="session-documents-title"]', "#session-documents-title"], "Les documents", "Ajoute des fichiers : les inscrit·es y ont accès aussitôt."),
      SESSION_TABS,
    ],
  },
  {
    id: "academy-session-feedback",
    title: "Les retours",
    matches: [session("feedback"), session("answers")],
    intro: "Ce qu'on retient de chaque séance, et ce que les inscrit·es ont répondu au formulaire.",
    sections: [
      section("Les retours", "Une note, un commentaire et une recommandation par retour, rangés par séance.", "Tu peux encoder toi-même un retour reçu de vive voix."),
      section("Les réponses", "« Comment as-tu connu cette formation ? » est posée partout ; la question libre se règle sur le type d'activité. Les réponses s'exportent en CSV."),
    ],
    tour: [
      step(['[data-testid="feedback-form"]'], "Noter une séance", "Choisis la séance, donne une note, ajoute un mot."),
      step(['[data-testid="feedback-session-group"]'], "Séance par séance", "Les retours reçus, regroupés."),
      SESSION_TABS,
    ],
  },
  {
    id: "academy-meeting-day",
    title: "Une séance",
    matches: [session("classes\\/(new|\\d+)")],
    intro: "Une séance est une date de la session : ses horaires, son lieu, son déroulé et la logistique qui va avec.",
    sections: [
      section(
        "Ce que voient les participant·es",
        "Le point de rendez-vous, le déroulé, l'hébergement, les repas et ce qu'il faut emporter s'affichent sur leur page d'activité.",
        "« À emporter » : une chose par ligne.",
      ),
      section("Animer", "Choisis qui anime cette séance parmi les contacts du Réseau Academy."),
    ],
    tour: [
      step(MAIN_FORM, "La séance", "Un titre et des horaires suffisent pour commencer. La logistique peut venir plus tard."),
      step(SUBMIT, "Enregistrer", "La séance rejoint la session et l'agenda."),
    ],
  },
  {
    id: "academy-registration",
    title: "Une inscription",
    matches: [session("registrations\\/\\d+"), /^\/projects\/\d+\/participants\/\d+\/registrations\/\d+$/],
    intro: "Tout sur la participation d'une personne : ses coordonnées, son statut, ses paiements et les e-mails qu'elle a reçus.",
    sections: [
      section(
        "Encaisser",
        "Encode un paiement reçu, envoie un lien de paiement, ou pose un échéancier.",
        "Un seul lien de paiement peut être ouvert à la fois : annule le premier avant d'en créer un autre.",
      ),
      section("Corriger", "Les coordonnées sont celles du contact : les corriger ici les corrige partout.", "La note reste entre membres de l'équipe."),
    ],
    tour: [
      step(PAGE_TITLE, "La personne", "Son nom, et la session à laquelle elle est inscrite."),
      step(['[data-testid="payment-row"]'], "Les paiements", "Ce qui est reçu, ce qui reste dû."),
      step(['[data-testid="email-row"]'], "Les e-mails", "Ce qui lui a été envoyé."),
      step(BREADCRUMB, "Revenir", "Le chemin te ramène à la liste des inscrit·es."),
    ],
  },
];

export const ACADEMY_ARTICLES: HelpArticle[] = [
  ...SESSION_ARTICLES,
  {
    id: "academy-activities",
    title: "Les activités d'Academy",
    matches: [academy("")],
    intro: "Toutes les sessions en cours et à venir : sur une frise, puis en liste, avec leurs dates, leurs inscrit·es et leur lieu.",
    sections: [
      section(
        "Trois mots à connaître",
        "Un type d'activité est le modèle, par exemple « Greffe de fruitiers ».",
        "Une session est une édition de ce type, avec ses dates et ses inscrit·es.",
        "Une séance est une journée de la session.",
      ),
      section("La frise", "Elle montre aussi les congés scolaires et signale les séances en conflit.", "Les flèches font défiler les mois, « Aujourd'hui » te ramène à la date du jour."),
    ],
    tour: [
      step(PAGE_ACTIONS, "Une nouvelle activité", "Lance une session en quelques questions."),
      ACADEMY_TABS,
      step(['[data-testid="frise"]'], "La frise", "Les séances de chaque session dans le temps. Clique pour ouvrir."),
      step(['main section[aria-labelledby="sessions-titre"]'], "Les sessions", "Les dates, les places prises et l'avancement du workflow."),
    ],
  },
  {
    id: "academy-new",
    title: "Nouvelle activité",
    matches: [academy("\\/sessions\\/new")],
    intro: "Quelques questions, dans l'ordre, pour créer une session : quel type, quand, où, avec qui, à quel prix.",
    sections: [section("Bon à savoir", "Le type choisi remplit déjà le prix, les formateur·rices et le workflow : tu n'ajustes que ce qui change.", "Tout reste modifiable ensuite dans les réglages de la session.")],
    tour: [step(['main section[aria-labelledby="nouvelle-section-1"]'], "On commence par le type", "La suite du formulaire s'ouvre une fois le type choisi.")],
  },
  {
    id: "academy-types",
    title: "Les types d'activité",
    matches: [academy("\\/types")],
    intro: "Le catalogue d'Academy : chaque type est un modèle dont naissent les sessions.",
    sections: [section("À quoi sert un type", "Il porte la couleur, le prix de base, les tarifs, les packs, les formateur·rices par défaut et le workflow.", "Changer un type prépare les prochaines sessions.")],
    tour: [
      step(PAGE_ACTIONS, "Un nouveau type", "Pour une activité qu'on ne proposait pas encore."),
      step(['main section[aria-labelledby="catalogue-titre"]'], "Le catalogue", "Ouvre un type pour le régler ou voir ses sessions."),
      step(SUBTABS, "Autour des activités", "Ce qui vient, le catalogue, et Semisto Experience."),
    ],
  },
  {
    id: "academy-type",
    title: "Un type d'activité",
    matches: [academy("\\/types\\/(new|\\d+)")],
    intro: "Le modèle des sessions : nom, description, couleur, prix de base, tarifs, packs et question d'inscription.",
    sections: [
      section(
        "Les prix",
        "Le prix de base est repris par chaque nouvelle session. L'acompte vide veut dire paiement intégral.",
        "Un tarif supplémentaire ou un pack se règle ici une fois pour toutes, puis s'ajuste session par session.",
      ),
      section("La question libre", "Elle s'affiche sur le formulaire d'inscription de toutes les sessions de ce type.", "Les notes, elles, restent internes à l'équipe."),
      section("Semisto Experience", "Coche la case pour ouvrir les dates de ce type aux propositions de formateur·rices."),
    ],
    tour: [
      step(MAIN_FORM, "Le modèle", "Ce que tu remplis ici, tu ne le retaperas plus à chaque session."),
      step(SUBMIT, "Enregistrer", "Les prochaines sessions partiront de ce modèle."),
    ],
  },
  {
    id: "academy-type-workflow",
    title: "Le workflow d'un type",
    matches: [academy("\\/types\\/\\d+\\/workflow")],
    intro: "Les étapes que suivra chaque session de ce type : une tâche, un e-mail ou un événement, à tel moment avant ou après la date.",
    sections: [
      section(
        "Composer",
        "Pars du workflow conseillé, puis ajuste-le étape par étape.",
        "Une tâche se coche à la main, ou toute seule dès que la donnée attendue existe dans la session.",
        "Un e-mail part de formations@semisto.org, et les réponses y arrivent.",
      ),
      section("Portée", "Un changement vaut pour les sessions à venir. Supprimer une étape retire aussi ce qu'elle devait créer."),
    ],
    tour: [
      step(['[data-testid="etape"]', 'main section[aria-labelledby="workflow-vide"]'], "Les étapes", "Dans l'ordre du temps. Ouvre une étape pour la modifier."),
      step(['main section[aria-labelledby="roles-titre"]'], "Les rôles", "Qui reçoit quelles tâches."),
    ],
  },
  {
    id: "academy-type-costs",
    title: "Le modèle de coûts",
    matches: [academy("\\/types\\/\\d+\\/costs")],
    intro: "Les coûts habituels d'une session de ce type. Chaque nouvelle session part de ce modèle pour calculer son prix.",
    sections: [section("Bien l'utiliser", "Note des montants réalistes : la salle, les repas, les formateur·rices, le matériel.", "Chaque session peut ensuite ajuster ses propres lignes, sans toucher au modèle.")],
    tour: [step(MAIN_FORM, "Les coûts", "Une ligne par poste. Celles qui ne servent pas restent à zéro."), step(BREADCRUMB, "Revenir", "Le chemin te ramène au type d'activité.")],
  },
  {
    id: "academy-type-sessions",
    title: "Les sessions d'un type",
    matches: [academy("\\/types\\/\\d+\\/sessions")],
    intro: "Toutes les éditions d'une même activité, passées et à venir, avec les notes laissées par l'équipe.",
    sections: [section("Pourquoi c'est utile", "Avant d'organiser la prochaine, relis ce qui a marché et combien de personnes sont venues.")],
    tour: [
      step(['main section[aria-labelledby="prochaines-titre"]'], "À venir", "Les prochaines dates de cette activité."),
      step(['main section[aria-labelledby="sessions-titre"]'], "Déjà passées", "L'historique, édition par édition."),
      step(['main section[aria-labelledby="notes-titre"]'], "Les notes", "Ce que l'équipe a retenu pour la prochaine fois."),
    ],
  },
  {
    id: "academy-participants",
    title: "Les participant·es",
    matches: [academy("\\/directory")],
    intro: "Toutes les personnes qui ont suivi une activité, avec leur solde dû, leur statut de membre et leur accès à My Semisto.",
    sections: [section("Retrouver quelqu'un", "Filtre par type d'activité ou par session.", "Ouvre une personne pour voir ses activités, ses paiements et ses notes.")],
    tour: [
      step(SUBTABS, "Quatre annuaires", "Participant·es, formateur·rices, lieux et Réseau Academy."),
      step(['main div[aria-label="Filtres"]'], "Filtrer", "Par type d'activité, puis par session."),
      step(['[data-testid="participants-tableau"]', "main table", '[data-testid="participant"]'], "La liste", "Le solde dû te dit qui relancer."),
    ],
  },
  {
    id: "academy-trainers",
    title: "Les formateur·rices",
    matches: [academy("\\/directory\\/trainers")],
    intro: "Les personnes qui animent. Quelqu'un apparaît ici dès qu'une session le nomme, qu'un type le propose, ou que tu l'ajoutes.",
    sections: [section("Ajouter quelqu'un", "Le bouton du haut l'ajoute à l'annuaire Academy.", "Avec un compte My Semisto, la personne retrouve ses activités dans son Espace formateur.")],
    tour: [step(PAGE_ACTIONS, "Ajouter", "Un·e formateur·rice qui n'anime pas encore."), step(['[data-testid="formateur"]', '[data-testid="formateurs-compte"]'], "L'équipe pédagogique", "Avec les activités animées par chacun·e."), step(SUBTABS, "Les autres annuaires", "Participant·es, lieux et Réseau Academy.")],
  },
  {
    id: "academy-venues-compare",
    title: "Comparer des lieux",
    matches: [academy("\\/directory\\/venues\\/compare")],
    intro: "Jusqu'à trois lieux côte à côte, pour la session et le nombre de personnes que tu cherches.",
    sections: [section("Décider", "« À compléter » veut dire que personne ne l'a encore noté, pas que c'est non.", "« Choisir ce lieu » l'inscrit sur la session cherchée. Pour une nouvelle activité, son formulaire s'ouvre avec le lieu déjà rempli.")],
    tour: [step(['main table'], "La comparaison", "Une ligne par question, une colonne par lieu."), step(BREADCRUMB, "Revenir", "Ta recherche t'attend dans la liste.")],
  },
  {
    id: "academy-venue-form",
    title: "Décrire un lieu",
    matches: [academy("\\/directory\\/venues\\/(new|\\d+\\/edit)")],
    intro: "Seul le nom est obligatoire. Chaque réponse en plus aide à choisir le bon lieu.",
    sections: [
      section("Les photos", "La première sert de couverture : avance celle qui montre le mieux l'endroit.", "Une légende dit ce qu'on voit : la salle, l'entrée, le terrain."),
      section("La carte", "Le point se place d'après l'adresse. Fais-le glisser si l'entrée est ailleurs."),
      section("Supprimer", "Préfère garder un lieu qui a déjà servi : l'historique des sessions reste lisible."),
    ],
    tour: [step(['main section[aria-label="Photos"]'], "Les photos", "Glisse-les ici, ou choisis-les."), step(SUBMIT, "Enregistrer", "La fiche et ses photos partent ensemble.")],
  },
  {
    id: "academy-venue",
    title: "La fiche d'un lieu",
    matches: [academy("\\/directory\\/venues\\/\\d+"), academy("\\/settings\\/venues\\/\\d+")],
    intro: "Tout ce qu'il faut pour décider, puis pour y être le jour même.",
    sections: [
      section("Choisir ce lieu", "Pour une session qui existe, c'est enregistré tout de suite, et ça s'annule.", "Pour une nouvelle activité, son formulaire s'ouvre avec le lieu déjà rempli."),
      section("Sur place", "Depuis ton téléphone, « Ajouter une photo » met la photo et sa légende sur la fiche.", "« Le jour J » garde les consignes de l'équipe : elles ne sont jamais montrées aux participant·es."),
    ],
    tour: [step(['main section[aria-label="Photos"]'], "Les photos", "Passe de l'une à l'autre, ou agrandis-en une."), step(PAGE_ACTIONS, "Choisir ou modifier", "Prends ce lieu pour une session, ou complète sa fiche."), step(BREADCRUMB, "Revenir", "Le chemin te ramène à la liste des lieux.")],
  },
  {
    id: "academy-venues",
    title: "Les lieux",
    matches: [academy("\\/directory\\/venues"), academy("\\/settings\\/venues")],
    intro: "Où faire la prochaine formation ? Dis ce que tu cherches : les lieux se trient, dans la liste et sur la carte.",
    sections: [
      section("Chercher", "Choisis la session, le nombre de personnes et ce qu'il te faut.", "Un lieu dont on ne sait pas tout reste dans « À vérifier » : il n'est jamais écarté pour une info manquante."),
      section("Comparer", "« Comparer » met jusqu'à trois lieux côte à côte."),
    ],
    tour: [step(['main section[aria-label="Ce que je cherche"]', '[data-testid="venue-criteria"]'], "Ce que tu cherches", "La liste et la carte suivent tout de suite."), step(['[data-testid="venue"]'], "Les lieux", "Un clic sur le nom le montre sur la carte."), step(PAGE_ACTIONS, "Un nouveau lieu", "Son nom et son adresse suffisent pour commencer.")],
  },
  {
    id: "academy-network",
    title: "Le Réseau Academy",
    matches: [academy("\\/directory\\/network")],
    intro: "Les contacts qui comptent pour Academy : partenaires, intervenant·es, personnes intéressées. Ils portent l'étiquette « academy ».",
    sections: [section("Ajouter quelqu'un", "« Nouveau contact » le crée avec la bonne étiquette.", "Pour un contact déjà connu du hub, cherche son nom ici, ou pose l'étiquette « academy » sur sa fiche.")],
    tour: [step(PAGE_ACTIONS, "Nouveau contact", "Il apparaît tout de suite dans le réseau."), step(['main [data-testid="reseau-etiquette"]'], "Filtrer", "Par étiquette, pour ne garder qu'un groupe."), step(['[data-testid="reseau-contact"]', SUBTABS[0]!], "Le réseau", "Ouvre une personne pour lire sa fiche et les commentaires.")],
  },
  {
    id: "academy-contact-form",
    title: "Un contact Academy, à remplir",
    matches: [academy("\\/contacts\\/new"), academy("\\/contacts\\/\\d+\\/edit")],
    intro: "La fiche d'une personne ou d'une organisation. Elle porte d'office l'étiquette « academy ».",
    sections: [
      section(
        "Les champs qui comptent",
        "L'adresse e-mail sert à tout : confirmations, liens de paiement, connexion.",
        "Le numéro de TVA est à remplir pour une organisation assujettie : il alimente le listing clients.",
        "La case « stage » ouvre à la personne une section pour se rendre disponible.",
      ),
    ],
    tour: [step(MAIN_FORM, "La fiche", "Un nom et une adresse e-mail suffisent pour commencer."), step(SUBMIT, "Enregistrer", "Le contact rejoint le Réseau Academy.")],
  },
  {
    id: "academy-contact",
    title: "La fiche d'un contact Academy",
    matches: [academy("\\/contacts\\/\\d+")],
    intro: "Le parcours d'une personne chez Academy : les activités suivies ou animées, ses paiements, les notes et les échanges.",
    sections: [section("À lire ici", "Les activités suivies et celles qu'elle anime.", "L'échéancier, si elle paie en plusieurs fois.", "Les commentaires de l'équipe : ils restent internes.")],
    tour: [step(PAGE_TITLE, "La personne", "Ses coordonnées et ses étiquettes."), step(['main section[aria-labelledby="t-academy"]'], "Son parcours", "Ce qu'elle a suivi, ce qu'elle a animé."), step(COMMENTS, "Les commentaires", "Laisse un mot pour l'équipe.")],
  },
  {
    id: "academy-tasks",
    title: "Les tâches d'Academy",
    matches: [academy("\\/tasks")],
    intro: "Les tâches de toutes les sessions sur un seul écran, regroupées par session.",
    sections: [section("Y voir clair", "« Les miennes » ne garde que ce qui t'est confié.", "Le filtre par session isole une activité.", "Une tâche cochée ici l'est aussi dans la session et dans « Mes tâches ».")],
    tour: [
      step(['main nav[aria-label="Quelles tâches"]'], "Toutes ou les miennes", "Commence par les tiennes, puis regarde celles de l'équipe."),
      step(['[data-testid="filtre-session"]'], "Une seule session", "Pour préparer la prochaine date."),
      step(PAGE_ACTIONS, "Nouvelle tâche", "Tu choisis la session et la liste où elle se range."),
    ],
  },
  {
    id: "academy-documents",
    title: "Les documents d'Academy",
    matches: [academy("\\/documents(\\/\\d+)?")],
    intro: "Les documents de l'équipe Academy : ce sont ceux du projet de l'équipe, montrés ici pour les avoir sous la main.",
    sections: [section("Bon à savoir", "Les supports d'une session se déposent dans la session : c'est là que les inscrit·es les trouvent.", "Si l'écran est vide, aucun projet d'équipe n'est rattaché au pôle Academy.")],
    tour: [ACADEMY_TABS],
  },
  {
    id: "academy-ideas",
    title: "Les idées",
    matches: [academy("\\/ideas(\\/new)?")],
    intro: "De la note d'une ligne à l'activité : note, creuse, crée.",
    sections: [
      section("De l'idée à l'activité", "Note l'idée en une ligne. Elle attend dans la réserve.", "« Creuser » la met en chantier et ouvre sa fiche : sept questions, une à la fois.", "Quand elle est prête, « Créer l'activité » en fait une session. La fiche reste, pour la refaire."),
      section("Trois à la fois", "Trois idées au maximum sont en chantier. Pour en creuser une autre, dis laquelle retourne en réserve : ses réponses restent."),
    ],
    tour: [
      step(['input[aria-label="Nouvelle idée"]'], "Noter une idée", "Une ligne suffit pour commencer."),
      step(['section[aria-labelledby="ideas-in-progress"]'], "En chantier", "Chaque fiche montre sa prochaine question."),
      step(['section[aria-labelledby="ideas-reserve"]'], "La réserve", "Cherche, filtre par thème, puis choisis « Creuser »."),
      ACADEMY_TABS,
    ],
  },
  {
    id: "academy-idea",
    title: "La fiche d'une idée",
    matches: [academy("\\/ideas\\/\\d+")],
    intro: "Sept questions : le lieu, la période, le public, ce qu'on en retient, le programme, l'animation et le prix.",
    sections: [
      section("Répondre", "La prochaine question est ouverte. Chaque réponse s'enregistre à part, dans l'ordre que tu veux.", "« Modifier », en haut, change le nom, le type d'activité, la durée, les places et la personne qui porte l'idée."),
      section("Créer sans attendre", "Tu peux créer l'activité avant d'avoir les sept réponses, et compléter la session après."),
    ],
    tour: [
      step(['[data-testid="question-venue"]'], "Les questions", "Une coche verte : c'est répondu."),
      step(['section[aria-labelledby="idea-ready"]'], "Où en est l'idée", "Ce qu'il manque, et le bouton pour créer l'activité."),
      step(['section[aria-labelledby="idea-notes"]'], "Les notes", "Tout ce qui ne rentre pas dans les sept questions."),
    ],
  },
  {
    id: "academy-idea-interest",
    title: "Tester l'envie",
    matches: [academy("\\/ideas\\/\\d+\\/interest")],
    intro: "Une question publique, à partager par un lien : qui viendrait, à quelle période, à ce prix ?",
    sections: [
      section("Ouvrir le test", "Propose une ou plusieurs périodes et un prix, puis copie le lien. On y répond sans compte.", "Après la première réponse, le prix ne change plus."),
      section("Lire les réponses", "« Ce que ça dit » compte les personnes disponibles à la période préférée et d'accord avec le prix, puis le compare au nombre qui couvre les frais.", "« Garder » écrit cette période dans la fiche."),
      section("Prévenir", "En créant l'activité, coche « Prévenir ». Chaque personne reçoit un seul e-mail, le jour où la session passe à « Publiée » ou « Confirmée » avec les inscriptions ouvertes à tous. Le test se clôt alors."),
    ],
    tour: [
      step(['section[aria-labelledby="interest-question"]', 'section[aria-labelledby="interest-verdict"]'], "Le test", "La question d'abord, ce que disent les réponses ensuite."),
      step(['section[aria-labelledby="interest-share"]', 'section[aria-labelledby="interest-how"]'], "Partager", "Un lien public, sans compte à créer."),
    ],
  },
  {
    id: "academy-idea-create",
    title: "Créer l'activité depuis l'idée",
    matches: [academy("\\/ideas\\/\\d+\\/create")],
    intro: "Il ne reste que la date : le reste vient de la fiche, et du type d'activité pour ce qu'elle ne dit pas.",
    sections: [section("Bon à savoir", "Une session s'ouvre, avec son programme, son prix et son texte. Tout s'y corrige ensuite.", "La fiche de l'idée reste dans Idées, pour refaire l'activité plus tard.")],
    tour: [step(['section[aria-labelledby="create-date"]'], "La date", "Les heures viennent du programme."), step(['section[aria-labelledby="create-taken"]'], "Repris de l'idée", "Vérifie, et complète la fiche si besoin."), step(SUBMIT, "Créer", "La session s'ouvre tout de suite.")],
  },
  {
    id: "academy-ideas-sorting",
    title: "Trier le carnet",
    matches: [academy("\\/ideas\\/sorting")],
    intro: "Rassembler les idées notées plusieurs fois, donner un thème aux autres, et mettre de côté ce qui n'est pas une activité.",
    sections: [section("Ce qui s'efface, et ce qui reste", "« Garder celle-ci » reprend les notes et les réponses des autres fiches, puis les retire du carnet.", "Une note mise de côté n'est pas supprimée : tu peux la remettre en réserve.")],
    tour: [step(['section[aria-labelledby="sort-duplicates"]'], "Les doublons", "Choisis la fiche à garder."), step(['section[aria-labelledby="sort-themes"]'], "Les thèmes", "Un clic range l'idée.")],
  },
  {
    id: "academy-report-finances",
    title: "Où en est l'argent",
    matches: [academy("\\/reporting\\/finances")],
    intro: "Ce qui est encaissé, ce qui est attendu et ce qui est en retard, pour toutes les sessions.",
    sections: [section("À faire en premier", "« En retard » compte les personnes à relancer. Ouvre la session pour les retrouver.", "Le reste à encaisser est détaillé session par session.")],
    tour: [
      step(['main section[aria-labelledby="argent-etat"]', "#argent-etat"], "Encaissé, attendu, en retard", "Le retard est ce qui demande un geste de ta part."),
      step(['main section[aria-labelledby="argent-bilan"]', "#argent-bilan"], "Le bilan", "Recettes, dépenses et solde net."),
      step(['[data-testid="reste"]'], "Session par session", "Où se trouve l'argent qui manque encore."),
      step(SUBTABS, "Finances, remplissage ou canaux", "Les autres onglets montrent les places prises et d'où viennent les inscriptions."),
    ],
  },
  {
    id: "academy-report-fill",
    title: "Le remplissage",
    matches: [academy("\\/reporting\\/occupancy")],
    intro: "Combien de places sont prises, activité par activité, pour savoir où porter la communication.",
    sections: [section("D'où viennent les places", "Ce sont celles déclarées sur la session ; à défaut, la somme des quotas de ses tarifs.")],
    tour: [step(SUBTABS, "Finances, remplissage ou canaux", "Trois lectures des mêmes sessions."), ACADEMY_TABS],
  },
  {
    id: "academy-report-channels",
    title: "Les canaux",
    matches: [academy("\\/reporting\\/channels")],
    intro: "Comment les inscrit·es ont connu nos activités, toutes sessions confondues, pour savoir quelle communication porte ses fruits.",
    sections: [
      section("Lire les pourcentages", "Ils portent sur les personnes qui ont répondu : la question est facultative.", "On peut cocher plusieurs canaux, le total peut donc dépasser 100 %."),
      section(
        "Suivre un site comme quefaire.be",
        "« D'où viennent les visites » liste les sites qui nous envoient du monde, avec leurs visiteurs et leurs inscriptions.",
        "Dans chaque annonce, mets un lien balisé : l'adresse de la page, puis ?utm_source=quefaire.be&utm_campaign=greffe-2027. La campagne s'affiche alors sous sa source.",
        "Une personne qui découvre l'activité un jour et revient s'inscrire le lendemain en direct compte en accès direct.",
      ),
    ],
    tour: [
      step(SUBTABS, "Finances, remplissage ou canaux", "Trois lectures des mêmes sessions."),
      step(['[data-testid="traffic-sources"]'], "D'où viennent les visites", "Les sites, réseaux et campagnes qui amènent des visiteurs, et combien s'inscrivent."),
      ACADEMY_TABS,
    ],
  },
  {
    id: "academy-promo-codes",
    title: "Les codes promo",
    matches: [academy("\\/settings\\/promo-codes")],
    intro: "Des codes à donner aux personnes concernées : un prix final, un pourcentage ou un montant en moins.",
    sections: [section("Suivre un code", "La liste montre combien de fois chacun a servi, et jusqu'à quand il est valable.", "Pour l'arrêter, ouvre-le et décoche « Code actif ».")],
    tour: [step(['[data-testid="nouveau-code"]', ...PAGE_ACTIONS], "Nouveau code", "Choisis ce qu'il fait et où il s'applique."), step(['[data-testid="codes"]', '[data-testid="codes-vide"]'], "Les codes", "Leur réduction, leur validité et leurs utilisations."), step(SUBTABS, "Codes ou bons-cadeaux", "Les bons-cadeaux ont leur propre écran.")],
  },
  {
    id: "academy-promo-code",
    title: "Un code promo",
    matches: [academy("\\/settings\\/promo-codes\\/(new|\\d+)")],
    intro: "Ce que fait le code, où il s'applique et combien de temps il est valable.",
    sections: [section("À vérifier", "Aucune activité choisie : le code vaut pour toutes.", "« Utilisations maximum » vide : pas de plafond.", "Le libellé sert à l'équipe, le public ne le voit jamais.")],
    tour: [step(MAIN_FORM, "Le code", "Un mot court, facile à dicter au téléphone."), step(SUBMIT, "Enregistrer", "Il fonctionne dès sa date de début.")],
  },
  {
    id: "academy-gift-vouchers",
    title: "Les bons-cadeaux",
    matches: [academy("\\/gift-vouchers")],
    intro: "Les bons à offrir, vendus en ligne aux particuliers et en nombre aux entreprises.",
    sections: [
      section("Vendre", "Crée un type de bon, puis partage le lien de la page d'achat sur le site ou dans la newsletter."),
      section("Un bon n'est pas arrivé ?", "« Renvoyer le bon » le fait repartir avec le même code et la même date de validité."),
      section("Les entreprises", "Elles commandent en nombre. La facture part tout de suite, les bons partent dès qu'elle est payée.", "La remise sur quantité est figée sur chaque commande."),
    ],
    tour: [
      step(['[data-testid="totaux"]'], "En un coup d'œil", "Les bons vendus, l'argent encaissé, les places offertes et utilisées."),
      step(['main section[aria-labelledby="bons-en-vente"]', "#bons-en-vente"], "Ce qu'on vend", "Les types de bons proposés sur la page d'achat."),
      step(['[data-testid="entreprises"]'], "L'offre entreprises", "La remise et les commandes en cours."),
      step(['main section[aria-labelledby="bons-vendus"]', "#bons-vendus"], "Les bons vendus", "Leur code et leur état."),
    ],
  },
  {
    id: "academy-experience",
    title: "Semisto Experience",
    matches: [academy("\\/experience")],
    intro: "Des dates ouvertes, sur lesquelles des formateur·rices proposent une activité. L'équipe retient une proposition par date.",
    sections: [
      section("Le chemin", "Publie d'abord la convention et la répartition.", "Invite des formateur·rices : leur lien personnel leur permet de proposer.", "Ouvre des dates, lis les propositions, retiens-en une."),
    ],
    tour: [step(['main nav[data-help="section-subtabs"]:last-of-type', ...SUBTABS], "Les cinq écrans", "Dates, formateur·rices, convention, répartition et messages."), step(['main section[aria-labelledby="experience-sans-type"]'], "Pour commencer", "Coche « Semisto Experience » sur le type d'activité concerné."), step(PAGE_TITLE, "Les dates", "Chaque date montre les propositions reçues.")],
  },
  {
    id: "academy-experience-trainers",
    title: "Les formateur·rices d'Experience",
    matches: [academy("\\/experience\\/trainers")],
    intro: "Les personnes invitées à proposer une activité, avec leur lien personnel.",
    sections: [section("Inviter", "Choisis un contact de l'annuaire Academy, ou une personne nouvelle.", "Le lien personnel suffit pour proposer : pas besoin d'un compte.")],
    tour: [step(PAGE_ACTIONS, "Inviter", "La personne reçoit son lien pour proposer une activité."), step(SUBTABS, "Autour d'Academy", "Reviens aux sessions à venir ou au catalogue.")],
  },
  {
    id: "academy-experience-agreement",
    title: "La convention d'Experience",
    matches: [academy("\\/experience\\/convention")],
    intro: "Le texte que les formateur·rices acceptent avant de proposer. Tant qu'aucune version n'est publiée, personne ne peut proposer.",
    sections: [section("Les versions", "Publier crée une nouvelle version : les précédentes restent lisibles, avec leur date.")],
    tour: [step(['main section[aria-labelledby="convention-texte"]', "#convention-texte"], "Le texte", "Mets-le en forme comme sur papier, puis publie."), step(['main section[aria-labelledby="convention-versions"]', "#convention-versions"], "Les versions", "Qui a publié quoi, et quand.")],
  },
  {
    id: "academy-experience-split",
    title: "La répartition d'Experience",
    matches: [academy("\\/experience\\/share-rules")],
    intro: "Comment se partage le bénéfice d'une session : la part du formateur ou de la formatrice, celle d'Academy, celle du projet.",
    sections: [section("Une règle ne se corrige pas", "Publies-en une nouvelle, à une autre date : la date de la session choisit laquelle s'applique.", "La clôture du bilan fige les parts.")],
    tour: [step(['main section[aria-labelledby="repartition-nouvelle"]', "#repartition-nouvelle"], "Une nouvelle répartition", "Trois pourcentages et une date de début."), step(['main section[aria-labelledby="repartition-historique"]', "#repartition-historique"], "L'historique", "Toutes les règles publiées.")],
  },
  {
    id: "academy-experience-messages",
    title: "Les messages d'Experience",
    matches: [academy("\\/experience\\/messages(\\/\\d+)?")],
    intro: "Les échanges entre les formateur·rices et leurs inscrit·es. L'équipe peut les lire et y répondre.",
    sections: [section("Comment ça marche", "Chacun écrit ici ou par e-mail : tout se retrouve dans le même fil.", "Un fil se ferme quand l'inscription est annulée.")],
    tour: [step(PAGE_TITLE, "Les fils", "Un fil par personne inscrite."), step(['main section[aria-labelledby="fil-repondre"]'], "Répondre", "Ta réponse part dans le même fil."), step(SUBTABS, "Autour d'Academy", "Reviens aux sessions à venir ou au catalogue.")],
  },
  {
    id: "academy-experience-date",
    title: "Une date Experience",
    matches: [academy("\\/experience\\/\\d+")],
    intro: "Une date ouverte et les propositions reçues. Retiens-en une : elle devient une session.",
    sections: [section("Fermer ou supprimer", "Une date qui a reçu des propositions ne se supprime pas : ferme-la, elle cesse d'être proposée.")],
    tour: [
      step(['main section[aria-labelledby="propositions-titre"]'], "Les propositions", "Compare-les, puis retiens celle qui convient."),
      step(['main section[aria-labelledby="date-reglages"]'], "Les réglages", "Le jour, le lieu, et si la date est encore ouverte."),
    ],
  },
];
