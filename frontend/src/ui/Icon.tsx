// Icônes au trait (24 px, trait 1,75), dessinées comme celles de la v1.
const PATHS = {
  accueil: "M4 11.5 12 5l8 6.5V19a1 1 0 0 1-1 1h-4.5v-5h-5v5H5a1 1 0 0 1-1-1z",
  messagerie:
    "M5 5h14a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H10l-4 3v-3H5a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z",
  // The « Mail » space: an envelope, and « À attribuer »: an inbox tray.
  mail: "M4 6h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1zM3.5 7l8.5 6.5L20.5 7",
  inboxTray: "M4 13l2.5-8h11L20 13v6H4zM4 13h5l1.5 2.5h3L15 13h5",
  // « Newsletters »: a newspaper; taken back: an arrow that turns round.
  newsletter:
    "M4 5h12v14H6a2 2 0 0 1-2-2zM16 9h4v8a2 2 0 0 1-2 2 2 2 0 0 1-2-2M7 8.5h6M7 12h6M7 15.5h6",
  undo: "M5 4.5v5h5M5.4 9.5a7.5 7.5 0 1 1-.9 4.5",
  // Formatting: bold, italic, bulleted and numbered lists.
  bold: "M7.5 5h5.25a3.4 3.4 0 0 1 0 6.8H7.5zM7.5 11.8h6a3.6 3.6 0 0 1 0 7.2h-6z",
  italic: "M10.5 5H17M7 19h6.5M14 5l-4 14",
  bullets:
    "M10 6.5h10M10 12h10M10 17.5h10M4.75 6.5h.01M4.75 12h.01M4.75 17.5h.01",
  numbers:
    "M10.5 6.5H20M10.5 12H20M10.5 17.5H20M4 5.5l1.5-1V9M3.9 15.6c.2-.8.8-1.1 1.5-1.1.8 0 1.4.5 1.4 1.2 0 1-1.6 1.6-2.9 3.3h3",
  // A picture: a frame, the sun, a hill.
  image:
    "M5 5h14a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zM4 16.5l4.5-4.5 4 4 2.5-2.5 5 4.5M15.5 9.25h.01",
  camera:
    "M4 8h3.2l1.6-2.5h6.4L16.8 8H20a1 1 0 0 1 1 1v9.5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V9a1 1 0 0 1 1-1zM12 16.5a3.25 3.25 0 1 0 0-6.5 3.25 3.25 0 0 0 0 6.5z",
  // What a venue offers: a room (a table and its screen), a bed, a pot, a tree, a bus.
  room: "M4 4.5h16v10H4zM12 14.5V20M8 20h8M12 4.5V3",
  bed: "M3 19v-13M3 16h18M21 19v-5.5a2.5 2.5 0 0 0-2.5-2.5H11v5M7 13a1.75 1.75 0 1 0 0-3.5A1.75 1.75 0 0 0 7 13z",
  pot: "M5 10h14v7a3 3 0 0 1-3 3H8a3 3 0 0 1-3-3zM3 10h18M9 6.5V4M12 6.5V4M15 6.5V4",
  tree: "M12 21v-8M12 16l3-2.5M12 3.5a5 5 0 0 0-4.6 3A4.25 4.25 0 0 0 8 15h8a4.25 4.25 0 0 0 .6-8.5A5 5 0 0 0 12 3.5z",
  bus: "M6 4h12a1.5 1.5 0 0 1 1.5 1.5V17h-15V5.5A1.5 1.5 0 0 1 6 4zM4.5 11.5h15M7 17v2.5M17 17v2.5M8 14.25h.01M16 14.25h.01",
  // « Envoyés »: a paper plane.
  plane: "M20.5 3.5L10.5 13.5M20.5 3.5l-6 17-4-7-7-4z",
  // « Transférer » : an arrow that stops at a bar, into another mailbox.
  transfer: "M4 12h12.5M11.5 7l5 5-5 5M20 5v14",
  // « Faire suivre » : the arrow of an answer, the other way.
  forward: "M14.5 5.5l5.5 5-5.5 5M20 10.5h-9.5A6.5 6.5 0 0 0 4 17v1.5",
  check: "M5 12.5l4.5 4.5L19 7.5",
  // The CRM (2026-12-24): a call, a meeting of people, and a flag for what is asked.
  telephone:
    "M6.5 4h3l1.5 4-2 1.5a11 11 0 0 0 5.5 5.5l1.5-2 4 1.5v3a1.5 1.5 0 0 1-1.6 1.5A16 16 0 0 1 5 5.6 1.5 1.5 0 0 1 6.5 4z",
  rencontre:
    "M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3.5 19a5.5 5.5 0 0 1 11 0M16 11a2.5 2.5 0 1 0 0-5M17 14a4.5 4.5 0 0 1 3.5 5",
  // CRM « Colonnes »: three columns of cards.
  colonnes: "M4 5h4v14H4zM10 5h4v9h-4zM16 5h4v11h-4z",
  drapeau: "M6 21V4M6 4.5h11l-2 4 2 4H6",
  agenda:
    "M5 6h14a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1zM4 10h16M8 4v4M16 4v4",
  taches: "M5 5h14v14H5zM8.5 12l2.5 2.5 4.5-5",
  // « Mes notes » : une feuille aux lignes, coin corné.
  notes: "M6 4h9l3 3v13H6zM15 4v3h3M9 11h6M9 14.5h6M9 18h4",
  projets:
    "M4 7a1 1 0 0 1 1-1h4l2 2h8a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1z",
  cloche: "M6 16V11a6 6 0 1 1 12 0v5l1.5 2h-15zM10 20a2 2 0 0 0 4 0",
  // « Aide » : un point d'interrogation dans un cercle (l'aide de l'écran, `help/`).
  aide: "M12 3.5a8.5 8.5 0 1 1 0 17 8.5 8.5 0 0 1 0-17zM9.6 9.4a2.5 2.5 0 0 1 4.9.7c0 1.7-2.5 2.1-2.5 3.7M12 16.9v.1",
  academy:
    "M3 9.5 12 5l9 4.5-9 4.5zM7 11.5V16c0 1.4 2.2 3 5 3s5-1.6 5-3v-4.5M21 9.5V15",
  contacts:
    "M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3.5 19c.6-3 2.8-5 5.5-5s4.9 2 5.5 5M16 6.5a2.5 2.5 0 0 1 0 5M17.5 14c1.7.6 2.7 2.5 3 5",
  // « Annuaire » : un carnet d'adresses à onglets (≠ « Contacts », deux silhouettes).
  annuaire:
    "M7 4h11a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zM4 8h3M4 12h3M4 16h3M12.5 12a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM9.5 16.5c.3-1.7 1.5-2.5 3-2.5s2.7.8 3 2.5",
  // « Marketplace » : une échoppe et son auvent.
  marketplace:
    "M5 4h14l1.5 5a2.8 2.8 0 0 1-5.6 0 2.9 2.9 0 0 1-5.8 0 2.8 2.8 0 0 1-5.6 0zM5.5 12v8h13v-8M10 20v-4.5h4V20",
  // « Pépinière »: a seedling in its pot.
  nursery:
    "M6.5 14h11l-1.3 6H7.8zM12 14V8.5M12 10.5C12 7.5 10 5.5 6.5 5.5c0 3 2 5 5.5 5zM12 8.5c0-2.8 1.8-4.5 5-4.5 0 2.8-1.8 4.5-5 4.5z",
  administratif: "M6 3h12v18l-3-2-3 2-3-2-3 2zM9 8h6M9 12h6M9 16h3",
  // Finances : une courbe qui monte sur ses axes.
  finances: "M4 4v16h16M7.5 15l3.5-4 3 2.5 4.5-5.5",
  recherche: "M11 5a6 6 0 1 1 0 12 6 6 0 0 1 0-12zM20 20l-4.5-4.5",
  // Les Sondages : des barres de résultats. La case cochée de la v1
  // (`cadre_icone(:sondages)`) se confondait, dans la barre, avec « Mes tâches ».
  playbook:
    "M5 4.5h9.5a2 2 0 0 1 2 2V20H7a2 2 0 0 1-2-2zM5 18a2 2 0 0 1 2-2h9.5M8.5 8h5M8.5 11h5M19 7v13",
  sondages: "M4 20h16M7 20v-6M12 20V6M17 20v-9",
  // « Outils d'équipe »: the v1 wrench (`cadre_icone(:outils_equipe)`).
  outils:
    "M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z",
  // L'aperçu d'une fiche (le tiroir de la liste des Contacts).
  oeil: "M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12zM12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6z",
  // « Plus » of the mobile tab bar: three bars, as in the Mobile mockup.
  plus: "M4 6h16M4 12h16M4 18h16",
  // Les signets : un marque-page.
  signets: "M7 4h10a1 1 0 0 1 1 1v15l-6-4-6 4V5a1 1 0 0 1 1-1z",
  // « Mes brouillons » : une feuille et un crayon.
  // Write something new: a sheet one writes on.
  compose:
    "M12 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-6M18.5 2.5a2.1 2.1 0 0 1 3 3L12 15l-4 1 1-4z",
  brouillons:
    "M6 4h8l4 4v5M6 4v16h6M9 10h5M9 13.5h3M14.5 20l5-5 1.5 1.5-5 5H14.5z",
  // Mon activité : un tracé de pouls.
  activite: "M3 12h4l2.5-6 5 12 2.5-6h4",
  // « Espace membre » : l'icône de l'interrupteur « Membre / Hub » de la v1.
  espaceMembre:
    "M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z",
  // « Mes activités » (member space): a ticket, the activities one has registered for (≠ « Academy », the lens).
  activites:
    "M4 8a2 2 0 0 0 2-2h12a2 2 0 0 0 2 2v2.5a1.5 1.5 0 0 0 0 3V16a2 2 0 0 0-2 2H6a2 2 0 0 0-2-2v-2.5a1.5 1.5 0 0 0 0-3zM14 6v12",
  // « Carnets » (member space): a stitched notebook (≠ « Playbook », the team manual).
  carnets:
    "M7 3h10a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H7zM7 3a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2M10.5 8h5M10.5 11.5h5",
  // « Missions » : Food Forest Heroes, tête + cape (bénévolat / super-héros).
  missions:
    "M12 7.5a2.75 2.75 0 1 0 0-5.5 2.75 2.75 0 0 0 0 5.5zM8 10.5c1.2-.8 2.5-1.3 4-1.3s2.8.5 4 1.3l3.2 10c-2.2-.7-4-.9-5.2-3.2C13.2 19.5 12.5 20.5 12 20.5s-1.2-1-2-3.2c-1.2 2.3-3 2.5-5.2 3.2z",
  // « Espace formateur » : un tableau sur son pied, comme devant un groupe.
  espaceFormateur: "M3 4h18M5 4v10h14V4M12 14v3M8 21l4-4 4 4",
  // « Semisto Experience » : une pousse, l'icône du menu de la v1.
  espaceExperience:
    "M7 20h10M10 20c5.5-2.5.8-6.4 3-10M9.5 9.4c1.1.8 1.8 2.2 2.3 3.7-2 .4-3.5.4-4.8-.3-1.2-.6-2.3-1.9-3-4.2 2.8-.5 4.4 0 5.5.8zM14.1 6a7 7 0 0 0-1.1 4c1.9-.1 3.3-.6 4.3-1.4 1-1 1.6-2.3 1.7-4.6-2.7.1-4 1-4.9 2z",
  // « Tout » : quatre cases, les quatre écrans du lanceur.
  tout: "M5 5h5v5H5zM14 5h5v5h-5zM5 14h5v5H5zM14 14h5v5h-5z",
  // « Heures » of the My Bar: a clock face.
  heures: "M12 3.5a8.5 8.5 0 1 1 0 17 8.5 8.5 0 0 1 0-17zM12 7.5V12l3 2",
  // Le lieu d'un événement : une épingle de carte.
  // A LinkedIn exchange on a contact card (CRM, 2026-12-30): the square with « in ».
  linkedin:
    "M5 4h14a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zM8.5 10.5V16M8.5 7.75v.01M11.75 16v-5.5M11.75 13.25a2.25 2.25 0 0 1 4.5 0V16",
  lieu: "M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 1 1 13 0c0 5.4-6.5 11-6.5 11zM12 12.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z",
  // « Rejoindre la visio »: a camera.
  // A folded map.
  map: "M9 4.5 3.5 7v12.5L9 17l6 2.5 5.5-2.5V4.5L15 7zM9 4.5V17M15 7v12.5",
  visio:
    "M4 7h11a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V8a1 1 0 0 1 1-1zM16 10.5l5-3v9l-5-3",
  // Down chevron.
  chevronBas: "M6 9l6 6 6-6",
  // Previous / next, the same strokes as the v1 nav chevrons.
  chevronGauche: "M15 5l-7 7 7 7",
  chevronDroite: "M9 5l7 7-7 7",
  flecheDroite: "M5 12h13.5M12.5 6l6 6-6 6",
  // « Mon compte ».
  compte:
    "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.5 20c.8-3.5 3.8-6 7.5-6s6.7 2.5 7.5 6",
  // « Adminland » : un engrenage, l'entrée admin du hub dans la rail.
  adminland:
    "M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z",
  // Tâches du collectif : une planchette à pince et ses lignes cochées.
  // Copier le lien : deux maillons de chaîne.
  lien: "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1",
  listes:
    "M9 4h6v3H9zM7 5.5H5.5V20h13V5.5H17M8 11l1.5 1.5L12 10M8 16l1.5 1.5L12 15M14 11.5h2.5M14 16.5h2.5",
  // Bibliothèque : des livres sur une étagère.
  bibliotheque:
    "M4 5h3v14H4zM9 5h3v14H9zM14 5h6l-1.5 14H15.5zM5.5 8h0M10.5 8h0",
  // « Discussions » du collectif : un porte-voix (annonces, veille, nouvelles).
  annonces:
    "M4 10v4h3l6 4V6L7 10zM16 9.5a3.5 3.5 0 0 1 0 5M18.5 7a7 7 0 0 1 0 10",
  // Bibliothèque : envoyer (flèche qui monte), télécharger (qui descend), ajouter.
  envoyer: "M12 15V4M7 9l5-5 5 5M4 15v4a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-4",
  telecharger: "M12 4v11M7 10l5 5 5-5M4 15v4a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-4",
  ajouter: "M12 5v14M5 12h14",
  dossier:
    "M3.5 6.5a1.5 1.5 0 0 1 1.5-1.5h4l2 2h8a1.5 1.5 0 0 1 1.5 1.5v9a1.5 1.5 0 0 1-1.5 1.5H5a1.5 1.5 0 0 1-1.5-1.5z",
  cadenas: "M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3",
  // Les gestes sur un élément : le menu ⋯, renommer, déplacer, copier le lien, jeter, fermer.
  points:
    "M3.8 12a1.2 1.2 0 1 0 2.4 0a1.2 1.2 0 1 0-2.4 0M10.8 12a1.2 1.2 0 1 0 2.4 0a1.2 1.2 0 1 0-2.4 0M17.8 12a1.2 1.2 0 1 0 2.4 0a1.2 1.2 0 1 0-2.4 0",
  crayon: "M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4",
  deplacer:
    "M3.5 6.5a1.5 1.5 0 0 1 1.5-1.5h4l2 2h8a1.5 1.5 0 0 1 1.5 1.5v9a1.5 1.5 0 0 1-1.5 1.5H5a1.5 1.5 0 0 1-1.5-1.5zM9 13h6M13 11l2 2-2 2",
  copier: "M9 9h10v11H9zM5 15V4h10",
  spam: "M8.3 3.5h7.4l4.8 4.8v7.4l-4.8 4.8H8.3l-4.8-4.8V8.3zM12 8v4.6M12 16h0",
  filtres:
    "M4 7h9M19 7h1M4 17h1M11 17h9M16 4.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5zM8 14.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z",
  corbeille: "M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3",
  // Messagerie: a channel (#), a new direct message (pencil on a sheet),
  // a thread (two speech lines), a muted channel (bell struck out), a star,
  // a moon (do not disturb), a paperclip and a reply arrow.
  canal: "M9 4 7 20M17 4l-2 16M4.5 9h15M3.5 15h15",
  nouveauMessage:
    "M12 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-6M18.5 2.5a2.1 2.1 0 0 1 3 3L12 15l-4 1 1-4z",
  fil: "M5 5h14a1 1 0 0 1 1 1v7a1 1 0 0 1-1 1h-7l-4 3v-3H5a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zM8 9h8M8 11.5h5",
  sourdine:
    "M6 16V11a6 6 0 0 1 9.6-4.8M18 10.5V16l1.5 2H8M10 20a2 2 0 0 0 4 0M4 4l16 16",
  arobase:
    "M12 8.5a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7zM15.5 8.5v5a2.5 2.5 0 0 0 5 0V12a8.5 8.5 0 1 0-3.4 6.8",
  etoile:
    "M12 3.5l2.6 5.3 5.9.9-4.25 4.1 1 5.8L12 16.9l-5.25 2.7 1-5.8L3.5 9.7l5.9-.9z",
  lune: "M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z",
  // Le son des nouveaux messages : un haut-parleur, avec ses ondes ou barré.
  son: "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11",
  sonCoupe: "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM16 9.5l5 5M21 9.5l-5 5",
  trombone:
    "M20 11.5l-8.2 8.2a5 5 0 0 1-7.1-7.1l8.5-8.5a3.3 3.3 0 0 1 4.7 4.7l-8.5 8.5a1.7 1.7 0 0 1-2.4-2.4L15 7",
  repondre: "M10 8 5 12.5l5 4.5M5.5 12.5H15a4 4 0 0 1 4 4V18",
  fermer: "M6 6l12 12M18 6 6 18",
  // How a payment came in: phone (Bancontact), card, bank (transfer), note
  // (cash), receipt (other), group (paid by someone else's pack), gift.
  payBancontact:
    "M8 3h8a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM11 18h2",
  payCard:
    "M4 5h16a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zM3 10h18M7 15h4",
  payTransfer: "M3 9l9-5 9 5zM5 9v8M10 9v8M14 9v8M19 9v8M3 20h18",
  payCash:
    "M3 7h18v10H3zM12 9.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5zM6 12h.01M18 12h.01",
  payOther: "M6 3h12v18l-3-2-3 2-3-2-3 2zM9 8h6M9 12h6",
  payPack:
    "M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3 20a6 6 0 0 1 12 0M16 5.5a3 3 0 0 1 0 5.5M18 14.5a6 6 0 0 1 3 5.5",
  payGift:
    "M4 9h16v4H4zM5.5 13v7h13v-7M12 9v11M12 9S7 9 7 6.5 11 4.5 12 9c1-4.5 5-5 5-2.5S12 9 12 9z",
  // Corbeille : remettre un élément à sa place (flèche qui revient).
  restaurer: "M4.5 12a7.5 7.5 0 1 0 2.2-5.3M4.5 4.5v3.7h3.7",
} as const;

export type IconName = keyof typeof PATHS;

// Every icon name, for the design system page (pages/DesignSystem.tsx).
export const ICON_NAMES = Object.keys(PATHS) as IconName[];

export function Icon({
  name,
  size = 18,
  label,
}: {
  name: IconName;
  size?: number;
  label?: string;
}) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.75}
      strokeLinecap="round"
      strokeLinejoin="round"
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
    >
      <path d={PATHS[name]} />
    </svg>
  );
}
