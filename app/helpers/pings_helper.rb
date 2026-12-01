module PingsHelper
  # ISC-65 — le corps d'un ping se rend par `chat_body` (ChatFormattingHelper),
  # la MÊME grammaire que le salon : @mentions surlignées, gras, italique, code,
  # citation, liens. Ce helper avait sa propre copie qui n'échappait et ne
  # surlignait que les mentions — un « **gras** » y restait littéral, et c'est
  # exactement ce qu'on voyait quand Nova répondait dans un ping (2026-09-15).
  # Une ligne de chat et un message de ping sont la même chose écrite à deux
  # endroits ; leur rendu ne doit pas diverger.
  #
  # Les handles viennent des mentions réellement enregistrées par le modèle, pas
  # d'un scan de la vue : ce qui est surligné est exactement ce qui a été notifié.
  def ping_mention_handles(message) = recorded_mention_handles(message)

  # ── #869 — QUI (ou QUOI) représente une conversation ─────────────────────────
  #
  # Le défaut d'origine n'était pas « Nova sort en tête » : c'était `autres.first`,
  # c'est-à-dire ÉLIRE UN VISAGE pour représenter une conversation à plusieurs.
  # Filtrer Nova aurait remplacé un visage arbitraire par un autre visage
  # arbitraire (retour Michael du 2026-08-24). Trois cas, et un seul d'entre eux
  # justifie un visage unique :
  #
  #   1. conversation à DEUX          → l'avatar de l'autre personne (juste) ;
  #   2. groupe avec IMAGE de groupe  → cette image (ISC-71) — c'est elle qui
  #      identifie la conversation, comme l'image d'un projet identifie un projet ;
  #   3. groupe SANS image            → plusieurs avatars empilés, aucun élu.
  #
  # Le dessin du cas 3 est une DÉDUCTION assumée : la géométrie du jeton de
  # groupe n'a jamais pu être mesurée chez Basecamp (VISUAL-SPEC §22).
  def ping_face_kind(conversation)
    return :cover if conversation.cover.attached?

    conversation.group? ? :stack : :person
  end

  # Le visage d'une conversation à deux : l'autre personne. Nova n'est pas
  # écartée ici — une conversation en tête-à-tête AVEC Nova est bien représentée
  # par Nova, c'est la seule personne en face.
  def ping_solo_face(conversation, viewer)
    (conversation.participants - [ viewer ]).first || viewer
  end

  # Les visages d'un groupe : des HUMAINS, et pas ceux qu'on a sous la main.
  # Nova est membre de toutes les conversations de projet — la laisser entrer
  # ici lui donnait quatre jetons sur cinq (constaté en prod le 2026-08-24).
  # Le même filtre existe déjà ailleurs dans le dépôt (`select(&:human?)`,
  # écran Adminland des projets) ; il manquait seulement ici.
  #
  # Repli sur le spectateur : un groupe dont Nova serait le seul autre
  # participant n'a pas de visage humain en face — il vaut mieux le nôtre qu'un
  # jeton vide.
  def ping_group_faces(conversation, viewer, limit: 2)
    autres = (conversation.participants - [ viewer ]).select(&:human?)
    (autres.presence || [ viewer ]).first(limit)
  end

  # Tous les humains de la conversation, spectateur compris — c'est la liste de
  # « qui va être notifié », le besoin que Michael a nommé.
  def ping_humans(conversation) = conversation.participants.select(&:human?)

  # Le badge de compte du jeton de groupe compte les HUMAINS, et pas les
  # participants. C'est la décision demandée par l'issue, et elle découle de ce
  # qu'on affiche : les visages empilés sont humains, un badge qui dirait « 5 »
  # au-dessus de quatre personnes qui parlent compterait Nova deux fois — une
  # fois comme membre invisible, une fois comme chiffre inexpliqué.
  def ping_group_count(conversation) = ping_humans(conversation).size
end
