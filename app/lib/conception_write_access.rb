# #1159 — QUI A LE DROIT D'ÉCRIRE SUR UN CHANTIER DESIGN, dit une seule fois.
#
# La règle vivait entière dans `ConceptionEditorRole`, un concern de contrôleur
# web : elle lisait la session, elle rendait une redirection. L'API ne pouvait
# donc ni la lire ni la rendre — et la parité des gestes du triage (#1159) se
# serait payée d'une recopie, c'est-à-dire d'une divergence à venir.
#
# Ce que cette classe tient : la DÉCISION (autorisé, ou refusé sous quel motif).
# Ce qu'elle ne tient pas : comment on la rend à l'appelant — un 303 avec une
# alerte à l'écran, un 403 avec un code en JSON. Chaque porte répond pour elle,
# mais aucune ne redéfinit la règle.
#
# Les deux motifs de refus ne se confondent pas (voir `ConceptionEditorRole`) :
#   coordination_read_only — un non-membre du projet ; il coordonne, il n'écrit
#     pas le chantier d'un autre, sauf les gestes de réunion ;
#   read_only — le rôle Lecteur d'ISC-503, un CHOIX de session d'un membre : il
#     annote et commente, il ne trace pas. Il n'existe pas à l'API (pas de
#     session) — `session_reader:` y vaut donc toujours false.
class ConceptionWriteAccess
  # Le motif de refus → sa clé de traduction. Les contrôleurs web traduisent, les
  # contrôleurs API rendent le motif nu comme code d'erreur : un client d'API n'a
  # pas à lire du français pour brancher son code.
  REFUSAL_KEYS = {
    read_only: "conceptio.editor.roles.read_only",
    coordination_read_only: "conceptio.editor.roles.coordination_read_only"
  }.freeze

  def self.translation_key(refusal) = REFUSAL_KEYS.fetch(refusal)

  # #1059 (ISC-950) — LES CHAMPS DU DESIGN, ET QUI LES ÉCRIT.
  #
  # La prochaine étape est une DÉCISION DE RÉUNION : on la note sur le chantier
  # qu'on regarde, sans en être membre. La surface du terrain et la date
  # d'arrivée sont des FAITS du chantier — elles appartiennent à ses membres.
  # La liste vit ici, pas dans un contrôleur : l'écran (`Projects::DesignsController`)
  # et l'API (`PATCH /api/v1/projects/{id}`) écrivent les mêmes champs, sinon
  # l'une des deux portes finit par en accepter un de plus que l'autre.
  COORDINATION_FIELDS = %w[design_next_step].freeze
  MEMBER_FIELDS = %w[design_area_m2 design_next_step design_received_on design_quote_euros design_kind].freeze

  def self.writable_fields(coordination_only) = coordination_only ? COORDINATION_FIELDS : MEMBER_FIELDS

  def initialize(user:, hub:, design_id:, session_reader: false)
    @user = user
    @hub = hub
    @design_id = design_id
    @session_reader = session_reader
  end

  # #1059 (ISC-950) — LE COORDINATEUR : IL EST LÀ PAR LE GRANT, PAS PAR LE PROJET.
  # La porte de lecture (`Project.design_coordination_for`) l'a laissé entrer ;
  # la question « suis-je membre ? » se pose ici, et se pose à la SPINE —
  # `accessible_to`, la règle inchangée.
  def coordination_only?
    return false unless @user && @hub
    return false if @design_id.blank?
    return @coordination_only if defined?(@coordination_only)

    @coordination_only = !Project.accessible_to(@user, @hub).exists?(id: @design_id)
  end

  # Un non-membre est Lecteur D'OFFICE et ne peut pas en sortir : c'est ce que
  # lisent les vues (bandeau, bascule) comme les gardes.
  def reader? = @session_reader || coordination_only?

  # Une écriture ORDINAIRE du chantier (porteurs, surface, date d'arrivée, tracé),
  # dont les trois gestes du devis : envoi, acceptation, nouvelle version.
  # nil = autorisé.
  def write_refusal
    return :coordination_read_only if coordination_only?
    return :read_only if @session_reader

    nil
  end

  # LES GESTES DE COORDINATION — prochaine étape et cycle de vie (phase, veille,
  # classement) : le non-membre passe, le Lecteur de session non (il a CHOISI de
  # ne pas écrire). nil = autorisé.
  def coordination_refusal
    return :read_only if @session_reader

    nil
  end
end
