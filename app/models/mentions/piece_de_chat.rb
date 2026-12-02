# La pièce du typeahead @mention d'un chat (salon ou ping) : qui on peut citer,
# et ce que la sélection insère. Sortie de `MentionsController` pour que la v1
# (`/mentions?campfire_id=` / `?ping_id=`) et l'API v2 lisent la MÊME liste.
#
# Les personnes sont celles qui peuvent lire la conversation (membres du projet
# du salon, participants du ping), données par l'appelant. L'insertion est du
# TEXTE (`@Prénom`), que `MentionScan` résout à l'envoi : la pièce ne décide
# de rien, elle propose.
class Mentions::PieceDeChat
  def initialize(hub:, personnes:, canal: false)
    @hub = hub
    @personnes = personnes.to_a
    @canal = canal
  end

  # #798 : la pièce d'un CHAT (salon ou ping) : ses personnes, et les GROUPES du
  # hub qui y ont au moins un membre. Un groupe cité ne fait entrer personne :
  # il prévient ceux de ses membres qui étaient déjà là (`MentionScan` applique
  # exactement la même borne au publish). D'où le compte affiché : celui des
  # JOIGNABLES ici, pas l'effectif total du groupe : annoncer « (12) » dans un
  # salon où trois d'entre eux seulement entendront serait un mensonge de neuf
  # personnes. Un groupe sans personne joignable n'est pas offert : le citer ne
  # préviendrait personne.
  #
  # La personne s'insère par son NOM (ce que `MentionScan` résout), le groupe
  # par son HANDLE (ce que `MentionParser#group_users` résout) : deux
  # vocabulaires, parce que ce sont deux résolveurs.
  def items
    items = @personnes.sort_by { |u| u.composed_name.to_s.downcase } # #1063
                      .map { |u| personne(u, insert: self.class.handle_de_chat(u)) }
    items += @hub.groups.order(:name).filter_map do |group|
      dans_la_piece = group.users.to_a & @personnes
      groupe(group, count: dans_la_piece.size) unless dans_la_piece.empty?
    end
    items = items.sort_by { |i| i[:name].to_s.downcase }
    @canal ? [ canal_item ] + items : items
  end

  # Le nom que MentionScan résout. #1063 : le PRÉNOM d'abord : les @mentions
  # passent au prénom, et `MentionScan#mention_handles` reconnaît les deux
  # formes. Le repli descend au nom complet puis à la partie locale de l'email.
  def self.handle_de_chat(user)
    user.first_name.to_s.strip.presence || user.composed_name || user.email_address.split("@").first
  end

  def self.personne(user, insert:)
    { name: user.display_name, insert: insert, search: "#{user.display_name} #{user.handle}", user: user }
  end

  def self.groupe(group, count: nil)
    { name: group.name, insert: group.handle, search: "#{group.name} #{group.handle}",
      count: count || group.group_memberships.count }
  end

  private

  def personne(user, insert:) = self.class.personne(user, insert:)
  def groupe(group, count: nil) = self.class.groupe(group, count:)

  # « @canal » (2026-10-26, façon Slack @channel) : en tête du menu d'un salon :
  # il prévient tous les membres du canal (`CampfireLine::CANAL`). Le compte est
  # celui des personnes joignables, hors IA.
  def canal_item
    { name: "@canal", insert: "canal", search: "canal channel #{I18n.t('ui.mention_canal')}",
      count: @personnes.count { |u| !u.ai? }, tag: I18n.t("ui.mention_canal") }
  end
end
